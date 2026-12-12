package com.example.hello;

import static org.assertj.core.api.Assertions.assertThat;

import java.net.URI;
import java.net.http.HttpClient;
import java.net.http.HttpRequest;
import java.net.http.HttpResponse;

import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.core.env.Environment;

/**
 * 実際にアプリを空いているポートで起動し、画面とヘルスチェックが応答するかを確かめる。
 * DB は使わないので、GitHub Actions 上でもそのまま実行できる。
 */
@SpringBootTest(webEnvironment = SpringBootTest.WebEnvironment.RANDOM_PORT)
class HelloApplicationTests {

    private final HttpClient http = HttpClient.newHttpClient();

    @Autowired
    private Environment environment;

    @Test
    void homeShowsHello() throws Exception {
        HttpResponse<String> response = get("/");
        assertThat(response.statusCode()).isEqualTo(200);
        assertThat(response.body()).contains("Hello, Deploy!");
    }

    @Test
    void apiInfoReturnsPort() throws Exception {
        HttpResponse<String> response = get("/api/info");
        assertThat(response.statusCode()).isEqualTo(200);
        assertThat(response.body()).contains("\"port\":\"" + port() + "\"");
    }

    @Test
    void healthIsUp() throws Exception {
        HttpResponse<String> response = get("/actuator/health");
        assertThat(response.statusCode()).isEqualTo(200);
        // deploy.sh はこの文字列でヘルスチェックしている
        assertThat(response.body()).contains("\"status\":\"UP\"");
    }

    private int port() {
        return Integer.parseInt(environment.getRequiredProperty("local.server.port"));
    }

    private HttpResponse<String> get(String path) throws Exception {
        HttpRequest request = HttpRequest.newBuilder(URI.create("http://localhost:" + port() + path)).GET().build();
        return http.send(request, HttpResponse.BodyHandlers.ofString());
    }
}
