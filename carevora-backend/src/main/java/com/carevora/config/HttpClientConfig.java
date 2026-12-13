package com.carevora.config;

import org.springframework.beans.factory.annotation.Value;
import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Configuration;
import org.springframework.web.client.RestTemplate;

/**
 * Configures the RestTemplate used by Spring Boot -> FastAPI AI microservice calls,
 * attaching the X-Carevora-Internal-Key service-to-service header when configured.
 */
@Configuration
public class HttpClientConfig {

    @Bean
    public RestTemplate restTemplate(
            @Value("${application.ai-service.api-key:}") String aiServiceApiKey,
            @Value("${application.ai-service.base-url:http://127.0.0.1:8000}") String aiServiceBaseUrl
    ) {
        RestTemplate template = new RestTemplate();
        String key = aiServiceApiKey != null ? aiServiceApiKey.trim() : "";
        String baseUrl = (aiServiceBaseUrl != null && aiServiceBaseUrl.endsWith("/"))
                ? aiServiceBaseUrl.substring(0, aiServiceBaseUrl.length() - 1)
                : (aiServiceBaseUrl != null ? aiServiceBaseUrl : "");

        if (!key.isEmpty()) {
            template.getInterceptors().add((request, body, execution) -> {
                String uri = request.getURI().toString();
                if (baseUrl.isEmpty() || uri.startsWith(baseUrl)) {
                    request.getHeaders().set("X-Carevora-Internal-Key", key);
                }
                return execution.execute(request, body);
            });
        }
        return template;
    }
}
