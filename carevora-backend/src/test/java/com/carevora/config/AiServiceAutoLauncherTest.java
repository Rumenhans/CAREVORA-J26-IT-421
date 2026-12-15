package com.carevora.config;

import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.io.TempDir;

import java.net.InetAddress;
import java.net.ServerSocket;
import java.nio.file.Files;
import java.nio.file.Path;

import static org.junit.jupiter.api.Assertions.*;

class AiServiceAutoLauncherTest {

    @Test
    void parseTargetEndpointDefaultsAndParsesUrl() {
        var parsed = AiServiceAutoLauncher.parseTargetEndpoint("http://127.0.0.1:8000");
        assertEquals("127.0.0.1", parsed.host());
        assertEquals(8000, parsed.port());

        var custom = AiServiceAutoLauncher.parseTargetEndpoint("http://localhost:8015/");
        assertEquals("localhost", custom.host());
        assertEquals(8015, custom.port());

        var fallback = AiServiceAutoLauncher.parseTargetEndpoint("");
        assertEquals("127.0.0.1", fallback.host());
        assertEquals(8000, fallback.port());
    }

    @Test
    void isLocalHostRecognizesLoopbackOnly() {
        assertTrue(AiServiceAutoLauncher.isLocalHost("127.0.0.1"));
        assertTrue(AiServiceAutoLauncher.isLocalHost("localhost"));
        assertTrue(AiServiceAutoLauncher.isLocalHost("::1"));
        assertFalse(AiServiceAutoLauncher.isLocalHost("ai.carevora.example.com"));
        assertFalse(AiServiceAutoLauncher.isLocalHost(null));
    }

    @Test
    void isPortListeningDetectsBoundEphemeralSocket() throws Exception {
        int port;
        try (ServerSocket socket = new ServerSocket(0, 1, InetAddress.getLoopbackAddress())) {
            port = socket.getLocalPort();
            assertTrue(AiServiceAutoLauncher.isPortListening("127.0.0.1", port));
        }
        assertFalse(AiServiceAutoLauncher.isPortListening("127.0.0.1", port));
    }

    @Test
    void resolveAiServiceDirFindsSiblingDirectory(@TempDir Path tempDir) throws Exception {
        Path aiDir = tempDir.resolve("carevora-ai-service");
        Path backendDir = tempDir.resolve("carevora-backend");
        Files.createDirectories(aiDir);
        Files.createDirectories(backendDir);
        Files.writeString(aiDir.resolve("main.py"), "app = None\n");

        Path foundFromBackend = AiServiceAutoLauncher.resolveAiServiceDir(backendDir, null);
        assertEquals(aiDir.normalize(), foundFromBackend);

        Path foundFromRoot = AiServiceAutoLauncher.resolveAiServiceDir(tempDir, null);
        assertEquals(aiDir.normalize(), foundFromRoot);
    }
}
