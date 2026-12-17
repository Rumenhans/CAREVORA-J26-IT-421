package com.carevora.config;

import jakarta.annotation.PreDestroy;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.boot.autoconfigure.condition.ConditionalOnProperty;
import org.springframework.boot.context.event.ApplicationReadyEvent;
import org.springframework.context.annotation.Profile;
import org.springframework.context.event.EventListener;
import org.springframework.stereotype.Component;

import java.io.BufferedReader;
import java.io.IOException;
import java.io.InputStreamReader;
import java.net.InetSocketAddress;
import java.net.Socket;
import java.net.URI;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.ArrayList;
import java.util.List;
import java.util.Locale;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.atomic.AtomicBoolean;
import java.util.concurrent.atomic.AtomicReference;

/**
 * Automatically starts the companion Python FastAPI AI/ML microservice (port 8000)
 * alongside the Spring Boot backend during local development so camera facial analysis
 * and multimodal endpoints work immediately from {@code gradlew bootRun}.
 */
@Component
@Profile("!test & !prod")
@ConditionalOnProperty(
        name = "application.ai-service.auto-start",
        havingValue = "true",
        matchIfMissing = true
)
public class AiServiceAutoLauncher {

    private static final Logger log = LoggerFactory.getLogger(AiServiceAutoLauncher.class);
    private static final int DEFAULT_PORT = 8000;
    private static final long PROBE_TIMEOUT_SECONDS = 45L;
    private static final int STARTUP_WAIT_SECONDS = 60;

    private final String aiServiceBaseUrl;
    private final String configuredWorkingDir;
    private final String configuredPythonExecutable;

    private final AtomicReference<Process> managedProcess = new AtomicReference<>();
    private final AtomicBoolean shutdownHookRegistered = new AtomicBoolean(false);
    private final AtomicBoolean stopping = new AtomicBoolean(false);

    @Autowired
    public AiServiceAutoLauncher(
            @Value("${application.ai-service.base-url:http://127.0.0.1:8000}") String aiServiceBaseUrl,
            @Value("${application.ai-service.working-dir:}") String configuredWorkingDir,
            @Value("${application.ai-service.python-executable:}") String configuredPythonExecutable
    ) {
        this.aiServiceBaseUrl = aiServiceBaseUrl;
        this.configuredWorkingDir = configuredWorkingDir;
        this.configuredPythonExecutable = configuredPythonExecutable;
    }

    @EventListener(ApplicationReadyEvent.class)
    public void onApplicationReady() {
        registerShutdownHook();
        Thread launcherThread = new Thread(this::startAiServiceIfNeeded, "carevora-ai-launcher");
        launcherThread.setDaemon(true);
        launcherThread.start();
    }

    void startAiServiceIfNeeded() {
        if (stopping.get()) {
            return;
        }

        TargetEndpoint endpoint = parseTargetEndpoint(aiServiceBaseUrl);
        if (!isLocalHost(endpoint.host())) {
            log.info("AI service URL ({}) is remote; skipping local Python auto-start.", aiServiceBaseUrl);
            return;
        }

        if (isPortListening(endpoint.host(), endpoint.port())) {
            log.info("Carevora AI/ML microservice already running on {}:{}.", endpoint.host(), endpoint.port());
            return;
        }

        Path aiDir = resolveAiServiceDir(Path.of("").toAbsolutePath().normalize(), configuredWorkingDir);
        if (aiDir == null) {
            log.warn("Could not locate carevora-ai-service/main.py; start the AI service manually on port {}.",
                    endpoint.port());
            return;
        }

        List<String> pythonCommand = resolveWorkingPythonCommand(aiDir, configuredPythonExecutable);
        if (pythonCommand == null) {
            log.warn("No Python environment with fastapi/uvicorn/torch found for {}; "
                    + "camera facial inference on port {} will stay offline until dependencies are installed.",
                    aiDir, endpoint.port());
            return;
        }

        if (stopping.get() || isPortListening(endpoint.host(), endpoint.port())) {
            return;
        }

        String bindHost = "localhost".equalsIgnoreCase(endpoint.host()) ? "127.0.0.1" : endpoint.host();
        List<String> cmd = new ArrayList<>(pythonCommand);
        cmd.addAll(List.of("-m", "uvicorn", "main:app", "--host", bindHost, "--port", String.valueOf(endpoint.port())));

        ProcessBuilder pb = new ProcessBuilder(cmd);
        pb.directory(aiDir.toFile());
        pb.environment().putIfAbsent("OMP_NUM_THREADS", "1");
        pb.environment().putIfAbsent("PYTHONUNBUFFERED", "1");
        pb.redirectErrorStream(true);

        try {
            log.info("Auto-starting Carevora AI/ML microservice on http://{}:{} from {} ...",
                    bindHost, endpoint.port(), aiDir);
            Process process = pb.start();
            managedProcess.set(process);
            startOutputDrainer(process);

            for (int i = 0; i < STARTUP_WAIT_SECONDS * 2; i++) {
                if (stopping.get()) {
                    stopAiService();
                    return;
                }
                if (!process.isAlive()) {
                    log.warn("Carevora AI/ML microservice exited prematurely with code {}.", process.exitValue());
                    managedProcess.compareAndSet(process, null);
                    return;
                }
                if (isPortListening(bindHost, endpoint.port())) {
                    log.info("Carevora AI/ML microservice is READY at http://{}:{} (webcam inference active).",
                            bindHost, endpoint.port());
                    return;
                }
                Thread.sleep(500);
            }
            log.info("Carevora AI/ML microservice process launched (PID {}) and still warming up on port {}.",
                    process.pid(), endpoint.port());
        } catch (InterruptedException e) {
            Thread.currentThread().interrupt();
        } catch (IOException e) {
            log.warn("Failed to auto-start Carevora AI/ML microservice: {}", e.getMessage());
        }
    }

    @PreDestroy
    public void stopAiService() {
        stopping.set(true);
        Process proc = managedProcess.getAndSet(null);
        if (proc == null) {
            return;
        }
        try {
            proc.descendants().forEach(ProcessHandle::destroy);
            proc.destroy();
            if (!proc.waitFor(3, TimeUnit.SECONDS)) {
                proc.descendants().forEach(ProcessHandle::destroyForcibly);
                proc.destroyForcibly();
            }
            log.info("Stopped managed Carevora AI/ML microservice.");
        } catch (InterruptedException e) {
            Thread.currentThread().interrupt();
            proc.destroyForcibly();
        } catch (Exception e) {
            log.warn("Error stopping managed Carevora AI/ML microservice: {}", e.getMessage());
        }
    }

    private void registerShutdownHook() {
        if (shutdownHookRegistered.compareAndSet(false, true)) {
            Runtime.getRuntime().addShutdownHook(new Thread(this::stopAiService, "carevora-ai-shutdown"));
        }
    }

    private void startOutputDrainer(Process process) {
        Thread readerThread = new Thread(() -> {
            try (BufferedReader reader = new BufferedReader(
                    new InputStreamReader(process.getInputStream(), StandardCharsets.UTF_8))) {
                String line;
                while ((line = reader.readLine()) != null) {
                    if (line.contains("Application startup complete")
                            || line.contains("Uvicorn running")
                            || line.contains("ERROR")
                            || line.contains("Traceback")
                            || line.contains("Exception")
                            || line.contains("Error")) {
                        log.info("[AI-Service] {}", line);
                    } else {
                        log.debug("[AI-Service] {}", line);
                    }
                }
            } catch (IOException ignored) {
            }
        }, "carevora-ai-log");
        readerThread.setDaemon(true);
        readerThread.start();
    }

    static TargetEndpoint parseTargetEndpoint(String baseUrl) {
        if (baseUrl == null || baseUrl.isBlank()) {
            return new TargetEndpoint("127.0.0.1", DEFAULT_PORT);
        }
        try {
            URI uri = URI.create(baseUrl.trim());
            String host = uri.getHost();
            if (host == null || host.isBlank()) {
                host = "127.0.0.1";
            }
            int port = uri.getPort() > 0 ? uri.getPort() : DEFAULT_PORT;
            return new TargetEndpoint(host, port);
        } catch (IllegalArgumentException e) {
            return new TargetEndpoint("127.0.0.1", DEFAULT_PORT);
        }
    }

    static boolean isLocalHost(String host) {
        if (host == null) {
            return false;
        }
        String normalized = host.trim().toLowerCase(Locale.ROOT);
        return "127.0.0.1".equals(normalized)
                || "localhost".equals(normalized)
                || "::1".equals(normalized)
                || "[::1]".equals(normalized);
    }

    static boolean isPortListening(String host, int port) {
        if (tryTcpConnect(host, port)) {
            return true;
        }
        if ("localhost".equalsIgnoreCase(host) && tryTcpConnect("127.0.0.1", port)) {
            return true;
        }
        if ("127.0.0.1".equals(host) && tryTcpConnect("::1", port)) {
            return true;
        }
        return false;
    }

    private static boolean tryTcpConnect(String host, int port) {
        try (Socket socket = new Socket()) {
            socket.connect(new InetSocketAddress(host, port), 400);
            return true;
        } catch (IOException e) {
            return false;
        }
    }

    static Path resolveAiServiceDir(Path baseDir, String configuredWorkingDir) {
        List<Path> candidates = new ArrayList<>();
        if (configuredWorkingDir != null && !configuredWorkingDir.isBlank()) {
            Path custom = Path.of(configuredWorkingDir.trim());
            candidates.add(custom.isAbsolute() ? custom.normalize() : baseDir.resolve(custom).normalize());
        }
        candidates.add(baseDir.resolve("carevora-ai-service").normalize());
        Path parent = baseDir.getParent();
        if (parent != null) {
            candidates.add(parent.resolve("carevora-ai-service").normalize());
            if (parent.getParent() != null) {
                candidates.add(parent.getParent().resolve("carevora-ai-service").normalize());
            }
        }
        for (Path candidate : candidates) {
            if (Files.isDirectory(candidate) && Files.isRegularFile(candidate.resolve("main.py"))) {
                return candidate;
            }
        }
        return null;
    }

    static List<String> resolveWorkingPythonCommand(Path aiDir, String configuredPythonExecutable) {
        List<List<String>> candidates = new ArrayList<>();
        if (configuredPythonExecutable != null && !configuredPythonExecutable.isBlank()) {
            candidates.add(List.of(configuredPythonExecutable.trim()));
        }

        boolean isWindows = System.getProperty("os.name", "").toLowerCase(Locale.ROOT).contains("win");
        Path repoRoot = aiDir.getParent();

        addVenvPythonCandidate(candidates, aiDir.resolve(".venv"), isWindows);
        addVenvPythonCandidate(candidates, aiDir.resolve("venv"), isWindows);
        if (repoRoot != null) {
            addVenvPythonCandidate(candidates, repoRoot.resolve(".venv"), isWindows);
            addVenvPythonCandidate(candidates, repoRoot.resolve("venv"), isWindows);
        }

        if (isWindows) {
            String localAppData = System.getenv("LOCALAPPDATA");
            if (localAppData != null && !localAppData.isBlank()) {
                for (String verDir : List.of("Python313", "Python312", "Python311")) {
                    Path exe = Path.of(localAppData, "Programs", "Python", verDir, "python.exe");
                    if (Files.isRegularFile(exe)) {
                        candidates.add(List.of(exe.toAbsolutePath().toString()));
                    }
                }
            }
            candidates.add(List.of("py", "-3.13"));
            candidates.add(List.of("py", "-3.12"));
            candidates.add(List.of("python"));
            candidates.add(List.of("py", "-3"));
            candidates.add(List.of("python3"));
        } else {
            candidates.add(List.of("python3"));
            candidates.add(List.of("python"));
        }

        // First pass: prefer a Python runtime with OpenCV CascadeClassifier for real webcam face detection
        for (List<String> candidate : candidates) {
            if (canRunAiServiceImports(candidate, aiDir, true)) {
                return candidate;
            }
        }
        // Second pass: fall back to any Python runtime with core AI packages
        for (List<String> candidate : candidates) {
            if (canRunAiServiceImports(candidate, aiDir, false)) {
                return candidate;
            }
        }
        return null;
    }

    private static void addVenvPythonCandidate(List<List<String>> candidates, Path venvDir, boolean isWindows) {
        Path exe = isWindows
                ? venvDir.resolve("Scripts").resolve("python.exe")
                : venvDir.resolve("bin").resolve("python");
        if (Files.isRegularFile(exe)) {
            candidates.add(List.of(exe.toAbsolutePath().toString()));
        }
    }

    private static boolean canRunAiServiceImports(
            List<String> pythonPrefix,
            Path workingDir,
            boolean requireHaarCascade
    ) {
        String script = requireHaarCascade
                ? "import importlib.util, os; "
                  + "ok = all(importlib.util.find_spec(m) for m in ('fastapi','uvicorn','torch','cv2')); "
                  + "cv2 = __import__('cv2') if ok else None; "
                  + "xml = os.path.join(getattr(getattr(cv2,'data',None),'haarcascades','') or '','haarcascade_frontalface_default.xml') if cv2 else ''; "
                  + "raise SystemExit(0 if (ok and hasattr(cv2,'CascadeClassifier') and os.path.isfile(xml)) else 1)"
                : "import importlib.util; raise SystemExit(0 if all(importlib.util.find_spec(m) for m in ('fastapi','uvicorn','torch')) else 1)";
        List<String> probeCmd = new ArrayList<>(pythonPrefix);
        probeCmd.addAll(List.of("-c", script));
        ProcessBuilder pb = new ProcessBuilder(probeCmd);
        pb.directory(workingDir.toFile());
        pb.environment().putIfAbsent("OMP_NUM_THREADS", "1");
        pb.redirectOutput(ProcessBuilder.Redirect.DISCARD);
        pb.redirectError(ProcessBuilder.Redirect.DISCARD);
        try {
            Process p = pb.start();
            boolean finished = p.waitFor(PROBE_TIMEOUT_SECONDS, TimeUnit.SECONDS);
            if (!finished) {
                p.destroyForcibly();
                return false;
            }
            return p.exitValue() == 0;
        } catch (InterruptedException e) {
            Thread.currentThread().interrupt();
            return false;
        } catch (IOException e) {
            return false;
        }
    }

    record TargetEndpoint(String host, int port) {}
}
