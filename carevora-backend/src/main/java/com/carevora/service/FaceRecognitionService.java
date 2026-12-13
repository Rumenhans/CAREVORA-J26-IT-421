package com.carevora.service;

import com.carevora.entity.User;
import com.carevora.exception.BadRequestException;
import com.fasterxml.jackson.databind.ObjectMapper;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.http.HttpEntity;
import org.springframework.http.HttpHeaders;
import org.springframework.http.MediaType;
import org.springframework.http.ResponseEntity;
import org.springframework.http.client.SimpleClientHttpRequestFactory;
import org.springframework.stereotype.Service;
import org.springframework.web.client.RestClientException;
import org.springframework.web.client.RestTemplate;

import javax.imageio.ImageIO;
import java.awt.Graphics2D;
import java.awt.RenderingHints;
import java.awt.image.BufferedImage;
import java.io.ByteArrayInputStream;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.Base64;
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import java.util.Optional;

/**
 * Extracts and matches facial embeddings for passwordless elder Face Login.
 *
 * Primary path: Calls the CAREVORA Python AI microservice (/api/ml/face/extract-embedding-base64).
 * Fallback path: If the Python AI service is offline, falls back cleanly to an in-process
 * illumination-normalized HOG + LBP + 2D-DCT facial descriptor so Face Login remains functional.
 */
@Service
public class FaceRecognitionService {

    private static final Logger log = LoggerFactory.getLogger(FaceRecognitionService.class);
    private static final double DEFAULT_THRESHOLD = 0.68;
    private static final double AMBIGUITY_MARGIN = 0.025;
    private static final double HIGH_CONFIDENCE_OVERRIDE = 0.85;
    private static final double MIN_LIVENESS_MAD = 0.15;
    private static final double MIN_LIVENESS_P95_DIFF = 1.5;
    private static final double MIN_LIVENESS_CORRELATION = 0.35;

    private final RestTemplate restTemplate;
    private final ObjectMapper objectMapper;
    private final String aiServiceBaseUrl;
    private String aiServiceApiKey = "";

    public FaceRecognitionService(
            RestTemplate restTemplate,
            ObjectMapper objectMapper,
            @Value("${application.ai-service.base-url:http://127.0.0.1:8000}") String aiServiceBaseUrl
    ) {
        SimpleClientHttpRequestFactory rf = new SimpleClientHttpRequestFactory();
        rf.setConnectTimeout(1500);
        rf.setReadTimeout(4000);
        this.restTemplate = new RestTemplate(rf);
        this.objectMapper = objectMapper;
        this.aiServiceBaseUrl = (aiServiceBaseUrl != null && aiServiceBaseUrl.endsWith("/"))
                ? aiServiceBaseUrl.substring(0, aiServiceBaseUrl.length() - 1)
                : aiServiceBaseUrl;
    }

    @org.springframework.beans.factory.annotation.Autowired(required = false)
    public void setAiServiceApiKey(@Value("${application.ai-service.api-key:}") String aiServiceApiKey) {
        this.aiServiceApiKey = aiServiceApiKey != null ? aiServiceApiKey.trim() : "";
    }

    public static class FaceEmbeddingPayload {
        public String engine;
        public double threshold;
        public double[] vector;

        public FaceEmbeddingPayload() {
        }

        public FaceEmbeddingPayload(String engine, double threshold, double[] vector) {
            this.engine = engine;
            this.threshold = threshold;
            this.vector = vector;
        }
    }

    public static class FaceMatchResult {
        private final User user;
        private final double similarity;
        private final String engine;

        public FaceMatchResult(User user, double similarity, String engine) {
            this.user = user;
            this.similarity = similarity;
            this.engine = engine;
        }

        public User getUser() {
            return user;
        }

        public double getSimilarity() {
            return similarity;
        }

        public String getEngine() {
            return engine;
        }
    }

    public FaceEmbeddingPayload extractEmbedding(String imageBase64) {
        if (imageBase64 == null || imageBase64.isBlank()) {
            throw new BadRequestException("Face photo is required.");
        }

        // 1. Primary path: Python AI Microservice
        try {
            String url = aiServiceBaseUrl + "/api/ml/face/extract-embedding-base64";
            HttpHeaders headers = new HttpHeaders();
            headers.setContentType(MediaType.APPLICATION_JSON);
            if (!aiServiceApiKey.isEmpty()) {
                headers.set("X-Carevora-Internal-Key", aiServiceApiKey);
            }

            Map<String, Object> body = new HashMap<>();
            body.put("image_base64", imageBase64);

            HttpEntity<Map<String, Object>> entity = new HttpEntity<>(body, headers);
            @SuppressWarnings("unchecked")
            ResponseEntity<Map<String, Object>> resp =
                    (ResponseEntity<Map<String, Object>>) (ResponseEntity<?>) restTemplate.postForEntity(url, entity, Map.class);

            Map<String, Object> respBody = resp.getBody();
            if (respBody != null) {
                boolean success = Boolean.TRUE.equals(respBody.get("success"));
                if (!success) {
                    String msg = respBody.get("message") != null
                            ? respBody.get("message").toString()
                            : "No face detected. Please look directly at the camera.";
                    throw new BadRequestException(msg);
                }

                Object embObj = respBody.get("embedding");
                if (embObj instanceof List<?> rawList && !rawList.isEmpty()) {
                    double[] vec = new double[rawList.size()];
                    for (int i = 0; i < rawList.size(); i++) {
                        vec[i] = ((Number) rawList.get(i)).doubleValue();
                    }
                    String engine = respBody.get("engine") != null
                            ? respBody.get("engine").toString()
                            : "carevora_ai_face";
                    double threshold = respBody.get("recommended_threshold") instanceof Number n
                            ? n.doubleValue()
                            : DEFAULT_THRESHOLD;
                    return new FaceEmbeddingPayload(engine, threshold, l2Normalize(vec));
                }
            }
        } catch (BadRequestException bre) {
            throw bre;
        } catch (RestClientException rce) {
            log.warn("Python AI face endpoint unreachable at {}; using local Java face descriptor fallback.", aiServiceBaseUrl);
        } catch (Exception ex) {
            log.warn("Python AI face endpoint error ({}); using local Java face descriptor fallback.", ex.getMessage());
        }

        // 2. Resilient local Java fallback when Python AI microservice is not running
        byte[] imageBytes = decodeBase64Image(imageBase64);
        return extractJavaFallbackEmbedding(imageBytes);
    }

    public String serializeEmbedding(FaceEmbeddingPayload payload) {
        try {
            return objectMapper.writeValueAsString(payload);
        } catch (Exception e) {
            throw new BadRequestException("Failed to serialize face profile: " + e.getMessage());
        }
    }

    public String extractAndSerializeEmbedding(String imageBase64) {
        FaceEmbeddingPayload payload = extractEmbedding(imageBase64);
        return serializeEmbedding(payload);
    }

    /**
     * Automatic anti-spoofing / liveness verification using two sequential live frames.
     * Rejects static replayed photos (near-zero inter-frame pixel motion) and mid-scan face swaps.
     */
    public void verifyLivenessPair(
            String primaryImageBase64,
            String secondaryImageBase64,
            FaceEmbeddingPayload primaryEmbedding
    ) {
        if (secondaryImageBase64 == null || secondaryImageBase64.isBlank()) {
            return;
        }

        byte[] bytes1 = decodeBase64Image(primaryImageBase64);
        byte[] bytes2 = decodeBase64Image(secondaryImageBase64);

        // Quick exact-byte replay check
        if (Arrays.equals(bytes1, bytes2)) {
            throw new BadRequestException(
                    "Liveness check failed: static photo detected. Please look live at the camera."
            );
        }

        try {
            BufferedImage img1 = ImageIO.read(new ByteArrayInputStream(bytes1));
            BufferedImage img2 = ImageIO.read(new ByteArrayInputStream(bytes2));
            if (img1 != null && img2 != null) {
                double[][] g1 = toGrayscaleMatrix(resizeImage(img1, 96, 96));
                double[][] g2 = toGrayscaleMatrix(resizeImage(img2, 96, 96));
                int count = 96 * 96;
                double[] diffs = new double[count];
                double diffSum = 0.0;
                double mean1 = 0.0;
                double mean2 = 0.0;
                int k = 0;
                for (int y = 0; y < 96; y++) {
                    for (int x = 0; x < 96; x++) {
                        double v1 = g1[y][x];
                        double v2 = g2[y][x];
                        double d = Math.abs(v1 - v2);
                        diffs[k++] = d;
                        diffSum += d;
                        mean1 += v1;
                        mean2 += v2;
                    }
                }
                Arrays.sort(diffs);
                double mad = diffSum / count;
                double p95Diff = diffs[(int) (count * 0.95)];

                if (mad < MIN_LIVENESS_MAD && p95Diff < MIN_LIVENESS_P95_DIFF) {
                    throw new BadRequestException(
                            "Liveness check failed: static photo detected. Please look live at the camera."
                    );
                }

                // Ensure both frames show a consistent scene/face (prevents mid-scan swap)
                mean1 /= count;
                mean2 /= count;
                double cov = 0.0;
                double var1 = 0.0;
                double var2 = 0.0;
                for (int y = 0; y < 96; y++) {
                    for (int x = 0; x < 96; x++) {
                        double a = g1[y][x] - mean1;
                        double b = g2[y][x] - mean2;
                        cov += a * b;
                        var1 += a * a;
                        var2 += b * b;
                    }
                }
                double denom = Math.sqrt(var1 * var2);
                double corr = denom > 1e-9 ? (cov / denom) : 1.0;
                if (corr < MIN_LIVENESS_CORRELATION) {
                    throw new BadRequestException(
                            "Too much movement detected during scan. Please hold steady and try again."
                    );
                }
            }
        } catch (BadRequestException bre) {
            throw bre;
        } catch (Exception ex) {
            log.warn("Pixel motion check skipped due to image decode note: {}", ex.getMessage());
        }
    }

    public Optional<FaceMatchResult> findBestMatch(FaceEmbeddingPayload probe, List<User> candidates) {
        if (probe == null || probe.vector == null || probe.vector.length == 0 || candidates == null || candidates.isEmpty()) {
            return Optional.empty();
        }

        User bestUser = null;
        double bestSim = -1.0;
        double secondBestSim = -1.0;
        double effectiveThreshold = DEFAULT_THRESHOLD;
        int compatibleCount = 0;

        for (User candidate : candidates) {
            if (candidate.getFaceEmbedding() == null || candidate.getFaceEmbedding().isBlank()) {
                continue;
            }
            FaceEmbeddingPayload stored = parseStoredEmbedding(candidate.getFaceEmbedding());
            if (stored == null || stored.vector == null) {
                continue;
            }
            if (!areEnginesCompatible(probe.engine, stored.engine)) {
                continue;
            }
            if (stored.vector.length != probe.vector.length) {
                continue;
            }
            compatibleCount++;

            double sim = cosineSimilarity(probe.vector, stored.vector);
            if (sim > bestSim) {
                secondBestSim = bestSim;
                bestSim = sim;
                bestUser = candidate;
            } else if (sim > secondBestSim) {
                secondBestSim = sim;
            }
        }

        log.info("Face match scan: engine={}, candidates={}, compatible={}, bestSim={}, threshold={}",
                probe.engine, candidates.size(), compatibleCount, String.format("%.4f", bestSim), effectiveThreshold);

        if (compatibleCount == 0 && !candidates.isEmpty()) {
            log.warn("No enrolled face profiles matched active engine '{}'.", probe.engine);
            return Optional.empty();
        }

        if (bestUser == null || bestSim < effectiveThreshold) {
            return Optional.empty();
        }

        // Reject ambiguous matches when multiple users score nearly identically below high confidence
        if (secondBestSim >= effectiveThreshold
                && (bestSim - secondBestSim) < AMBIGUITY_MARGIN
                && bestSim < HIGH_CONFIDENCE_OVERRIDE) {
            return Optional.empty();
        }

        return Optional.of(new FaceMatchResult(bestUser, bestSim, probe.engine));
    }

    private static boolean areEnginesCompatible(String engineA, String engineB) {
        if (engineA == null || engineB == null) return true;
        if (engineA.equals(engineB)) return true;
        boolean aHog = engineA.contains("hog_lbp_dct");
        boolean bHog = engineB.contains("hog_lbp_dct");
        return aHog && bHog;
    }

    private FaceEmbeddingPayload parseStoredEmbedding(String json) {
        try {
            return objectMapper.readValue(json, FaceEmbeddingPayload.class);
        } catch (Exception e) {
            return null;
        }
    }

    public static double cosineSimilarity(double[] a, double[] b) {
        if (a == null || b == null || a.length != b.length || a.length == 0) {
            return -1.0;
        }
        double dot = 0.0;
        double normA = 0.0;
        double normB = 0.0;
        for (int i = 0; i < a.length; i++) {
            dot += a[i] * b[i];
            normA += a[i] * a[i];
            normB += b[i] * b[i];
        }
        double denom = Math.sqrt(normA) * Math.sqrt(normB);
        if (denom <= 1e-12) {
            return -1.0;
        }
        return dot / denom;
    }

    private static double[] l2Normalize(double[] vec) {
        double sumSq = 0.0;
        for (double v : vec) {
            sumSq += v * v;
        }
        double norm = Math.sqrt(sumSq);
        if (norm <= 1e-12) {
            return vec;
        }
        double[] out = new double[vec.length];
        for (int i = 0; i < vec.length; i++) {
            out[i] = Math.round((vec[i] / norm) * 1_000_000.0) / 1_000_000.0;
        }
        return out;
    }

    private static byte[] decodeBase64Image(String imageBase64) {
        try {
            String raw = imageBase64.trim();
            int commaIdx = raw.indexOf(',');
            if (raw.toLowerCase().startsWith("data:") && commaIdx >= 0) {
                raw = raw.substring(commaIdx + 1);
            }
            return Base64.getDecoder().decode(raw);
        } catch (IllegalArgumentException e) {
            throw new BadRequestException("Invalid face image encoding.");
        }
    }

    /**
     * Built-in pure-Java illumination-normalized HOG + LBP + 2D-DCT face descriptor fallback.
     */
    private static FaceEmbeddingPayload extractJavaFallbackEmbedding(byte[] imageBytes) {
        BufferedImage img;
        try {
            img = ImageIO.read(new ByteArrayInputStream(imageBytes));
        } catch (Exception e) {
            throw new BadRequestException("Unable to read face photo: " + e.getMessage());
        }
        if (img == null) {
            throw new BadRequestException("Unsupported or corrupted face photo format.");
        }

        int w = img.getWidth();
        int h = img.getHeight();
        if (w < 48 || h < 48) {
            throw new BadRequestException("Image is too small. Please move closer to the camera.");
        }

        int maxDim = 640;
        if (Math.max(w, h) > maxDim) {
            double scale = maxDim / (double) Math.max(w, h);
            int nw = Math.max(48, (int) Math.round(w * scale));
            int nh = Math.max(48, (int) Math.round(h * scale));
            img = resizeImage(img, nw, nh);
            w = nw;
            h = nh;
        }

        // Compute luminance stats & YCrCb skin mask
        double sumLum = 0.0;
        double sumLumSq = 0.0;
        int totalPixels = w * h;
        int searchH = (int) (h * 0.88);
        List<Integer> skinXs = new ArrayList<>();
        List<Integer> skinYs = new ArrayList<>();

        for (int y = 0; y < h; y++) {
            for (int x = 0; x < w; x++) {
                int rgb = img.getRGB(x, y);
                double r = (rgb >> 16) & 0xFF;
                double g = (rgb >> 8) & 0xFF;
                double b = rgb & 0xFF;
                double lum = 0.299 * r + 0.587 * g + 0.114 * b;
                sumLum += lum;
                sumLumSq += lum * lum;

                if (y < searchH) {
                    double cr = (r - lum) * 0.713 + 128.0;
                    double cb = (b - lum) * 0.564 + 128.0;
                    if (cr >= 128.0 && cr <= 182.0 && cb >= 74.0 && cb <= 135.0
                            && lum >= 25.0 && r > g && r > b) {
                        skinXs.add(x);
                        skinYs.add(y);
                    }
                }
            }
        }

        double meanLum = sumLum / totalPixels;
        double stdLum = Math.sqrt(Math.max(0.0, (sumLumSq / totalPixels) - (meanLum * meanLum)));
        if (stdLum < 12.0) {
            throw new BadRequestException("No face detected. Frame appears blank or has too little contrast.");
        }
        if (meanLum < 18.0) {
            throw new BadRequestException("Lighting is too dark. Please face a brighter light and try again.");
        }
        if (meanLum > 246.0) {
            throw new BadRequestException("Image is overexposed. Please avoid direct glare and try again.");
        }

        double skinRatio = skinXs.size() / (double) Math.max(1, w * searchH);
        if (skinRatio < 0.025 || skinXs.size() < 200) {
            throw new BadRequestException("No face detected. Please position your face clearly inside the frame.");
        }

        int[] xsArr = skinXs.stream().mapToInt(Integer::intValue).sorted().toArray();
        int[] ysArr = skinYs.stream().mapToInt(Integer::intValue).sorted().toArray();
        int xMin = xsArr[(int) (xsArr.length * 0.08)];
        int xMax = xsArr[Math.min(xsArr.length - 1, (int) (xsArr.length * 0.92))];
        int yMin = ysArr[(int) (ysArr.length * 0.08)];
        int yMax = ysArr[Math.min(ysArr.length - 1, (int) (ysArr.length * 0.92))];

        int fw = xMax - xMin;
        int fh = yMax - yMin;
        if (fw < 32 || fh < 32) {
            throw new BadRequestException("Face appears too small or far away. Please move closer to the camera.");
        }

        int cx = (xMin + xMax) / 2;
        int cy = (yMin + yMax) / 2;
        int side = (int) Math.min(Math.max(fw, fh) * 1.12, Math.min(w, h));
        side = Math.max(side, 48);
        int left = Math.max(0, Math.min(cx - side / 2, w - side));
        int top = Math.max(0, Math.min(cy - side / 2, h - side));
        int cropW = Math.min(side, w - left);
        int cropH = Math.min(side, h - top);

        BufferedImage crop = img.getSubimage(left, top, cropW, cropH);

        // Edge energy validation on 64x64 grayscale crop
        double[][] gray64Raw = toGrayscaleMatrix(resizeImage(crop, 64, 64));
        double edgeSum = 0.0;
        int edgeCount = 0;
        for (int y = 1; y < 63; y++) {
            for (int x = 1; x < 63; x++) {
                edgeSum += Math.abs(gray64Raw[y][x + 1] - gray64Raw[y][x - 1])
                        + Math.abs(gray64Raw[y + 1][x] - gray64Raw[y - 1][x]);
                edgeCount++;
            }
        }
        if ((edgeSum / Math.max(1, edgeCount)) < 6.0) {
            throw new BadRequestException("Face details are not clear enough. Please look directly at the camera.");
        }

        double[][] gray96 = normalizeGray(toGrayscaleMatrix(resizeImage(crop, 96, 96)));
        double[][] gray64 = normalizeGray(gray64Raw);
        double[][] gray48 = normalizeGray(toGrayscaleMatrix(resizeImage(crop, 48, 48)));

        double[] hog = computeHog(gray96);
        double[] lbp = computeLbp(gray64);
        double[] dct = computeDct(gray48);

        double[] combined = new double[hog.length + lbp.length + dct.length];
        int idx = 0;
        for (double v : hog) combined[idx++] = 0.50 * v;
        for (double v : lbp) combined[idx++] = 0.25 * v;
        for (double v : dct) combined[idx++] = 0.25 * v;

        return new FaceEmbeddingPayload("java_hog_lbp_dct_v1", DEFAULT_THRESHOLD, l2Normalize(combined));
    }

    private static BufferedImage resizeImage(BufferedImage src, int width, int height) {
        BufferedImage dst = new BufferedImage(width, height, BufferedImage.TYPE_INT_RGB);
        Graphics2D g2 = dst.createGraphics();
        g2.setRenderingHint(RenderingHints.KEY_INTERPOLATION, RenderingHints.VALUE_INTERPOLATION_BILINEAR);
        g2.drawImage(src, 0, 0, width, height, null);
        g2.dispose();
        return dst;
    }

    private static double[][] toGrayscaleMatrix(BufferedImage img) {
        int h = img.getHeight();
        int w = img.getWidth();
        double[][] mat = new double[h][w];
        for (int y = 0; y < h; y++) {
            for (int x = 0; x < w; x++) {
                int rgb = img.getRGB(x, y);
                double r = (rgb >> 16) & 0xFF;
                double g = (rgb >> 8) & 0xFF;
                double b = rgb & 0xFF;
                mat[y][x] = 0.299 * r + 0.587 * g + 0.114 * b;
            }
        }
        return mat;
    }

    private static double[][] normalizeGray(double[][] mat) {
        int h = mat.length;
        int w = mat[0].length;
        double sum = 0.0;
        double sumSq = 0.0;
        int n = h * w;
        for (double[] row : mat) {
            for (double v : row) {
                sum += v;
                sumSq += v * v;
            }
        }
        double mean = sum / n;
        double std = Math.sqrt(Math.max(0.0, (sumSq / n) - (mean * mean)));
        double[][] out = new double[h][w];
        for (int y = 0; y < h; y++) {
            for (int x = 0; x < w; x++) {
                double z = std > 1e-5 ? (mat[y][x] - mean) / std : 0.0;
                z = Math.max(-3.0, Math.min(3.0, z));
                out[y][x] = (z + 3.0) / 6.0;
            }
        }
        return out;
    }

    private static double[] computeHog(double[][] gray96) {
        int grid = 6;
        int cell = 16;
        int bins = 8;
        double[] feats = new double[grid * grid * bins];
        for (int r = 0; r < grid; r++) {
            for (int c = 0; c < grid; c++) {
                int base = (r * grid + c) * bins;
                for (int y = r * cell; y < (r + 1) * cell; y++) {
                    int y0 = Math.max(0, y - 1);
                    int y1 = Math.min(95, y + 1);
                    for (int x = c * cell; x < (c + 1) * cell; x++) {
                        int x0 = Math.max(0, x - 1);
                        int x1 = Math.min(95, x + 1);
                        double gx = gray96[y][x1] - gray96[y][x0];
                        double gy = gray96[y1][x] - gray96[y0][x];
                        double mag = Math.hypot(gx, gy);
                        double ang = Math.atan2(gy, gx);
                        if (ang < 0) ang += Math.PI;
                        if (ang >= Math.PI) ang -= Math.PI;
                        int bin = Math.min(bins - 1, (int) (ang / Math.PI * bins));
                        feats[base + bin] += mag;
                    }
                }
            }
        }
        return l2Normalize(feats);
    }

    private static double[] computeLbp(double[][] gray64) {
        int[][] offsets = {{-1, -1}, {-1, 0}, {-1, 1}, {0, 1}, {1, 1}, {1, 0}, {1, -1}, {0, -1}};
        int grid = 4;
        double[] feats = new double[grid * grid * 16];
        int qh = 62;
        int qw = 62;
        for (int y = 1; y < 63; y++) {
            int gr = Math.min(grid - 1, ((y - 1) * grid) / qh);
            for (int x = 1; x < 63; x++) {
                int gc = Math.min(grid - 1, ((x - 1) * grid) / qw);
                double center = gray64[y][x];
                int code = 0;
                for (int k = 0; k < 8; k++) {
                    if (gray64[y + offsets[k][0]][x + offsets[k][1]] >= center) {
                        code |= (1 << k);
                    }
                }
                int bin = (code >> 4) & 0x0F;
                feats[(gr * grid + gc) * 16 + bin] += 1.0;
            }
        }
        return l2Normalize(feats);
    }

    private static double[] computeDct(double[][] gray48) {
        int n = 48;
        int kMax = 8;
        double[][] cosTable = new double[kMax][n];
        for (int k = 0; k < kMax; k++) {
            double alpha = (k == 0) ? Math.sqrt(1.0 / n) : Math.sqrt(2.0 / n);
            for (int i = 0; i < n; i++) {
                cosTable[k][i] = alpha * Math.cos(((2.0 * i + 1.0) * k * Math.PI) / (2.0 * n));
            }
        }
        // Separable 2D DCT: first along columns, then rows (only top-left 8x8)
        double[][] tmp = new double[n][kMax];
        for (int y = 0; y < n; y++) {
            for (int v = 0; v < kMax; v++) {
                double s = 0.0;
                for (int x = 0; x < n; x++) {
                    s += gray48[y][x] * cosTable[v][x];
                }
                tmp[y][v] = s;
            }
        }
        double[] feats = new double[kMax * kMax - 1];
        int idx = 0;
        for (int u = 0; u < kMax; u++) {
            for (int v = 0; v < kMax; v++) {
                if (u == 0 && v == 0) continue;
                double s = 0.0;
                for (int y = 0; y < n; y++) {
                    s += tmp[y][v] * cosTable[u][y];
                }
                feats[idx++] = s;
            }
        }
        return l2Normalize(feats);
    }
}
