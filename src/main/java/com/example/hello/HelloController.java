package com.example.hello;

import java.net.InetAddress;
import java.net.UnknownHostException;
import java.time.ZoneId;
import java.time.ZonedDateTime;
import java.time.format.DateTimeFormatter;
import java.util.LinkedHashMap;
import java.util.Map;

import jakarta.servlet.http.HttpServletRequest;

import org.springframework.beans.factory.annotation.Value;
import org.springframework.http.MediaType;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.RestController;
import org.springframework.web.util.HtmlUtils;

/**
 * デプロイ確認用の画面。
 * どのポート（8081 / 8082）で、どのバージョン・コミットが動いているかを表示する。
 */
@RestController
public class HelloController {

    private static final DateTimeFormatter FORMAT = DateTimeFormatter.ofPattern("yyyy-MM-dd HH:mm:ss");

    private final String version;
    private final String commit;
    private final String startedAt;

    public HelloController(@Value("${app.version:unknown}") String version,
                           @Value("${app.commit:unknown}") String commit) {
        this.version = version;
        this.commit = commit;
        this.startedAt = ZonedDateTime.now(ZoneId.of("Asia/Tokyo")).format(FORMAT);
    }

    /** ブラウザで開く画面 */
    @GetMapping(value = "/", produces = MediaType.TEXT_HTML_VALUE)
    public String home(HttpServletRequest request) {
        Map<String, String> info = info(request);
        StringBuilder rows = new StringBuilder();
        info.forEach((key, value) -> rows.append("<tr><th>")
                .append(HtmlUtils.htmlEscape(key))
                .append("</th><td>")
                .append(HtmlUtils.htmlEscape(value))
                .append("</td></tr>"));

        return """
                <!DOCTYPE html>
                <html lang="ja">
                <head>
                  <meta charset="UTF-8">
                  <title>Hello, Deploy!</title>
                  <style>
                    body { font-family: sans-serif; margin: 40px; color: #172b4d; }
                    table { border-collapse: collapse; }
                    th, td { border: 1px solid #c1c7d0; padding: 6px 12px; text-align: left; }
                    th { background: #f1f2f4; }
                  </style>
                </head>
                <body>
                  <h1>Hello, Deploy!</h1>
                  <table>%s</table>
                </body>
                </html>
                """.formatted(rows);
    }

    /** 同じ内容を JSON で返す（curl での確認用） */
    @GetMapping("/api/info")
    public Map<String, String> apiInfo(HttpServletRequest request) {
        return info(request);
    }

    private Map<String, String> info(HttpServletRequest request) {
        Map<String, String> info = new LinkedHashMap<>();
        info.put("port", String.valueOf(request.getLocalPort()));
        info.put("version", version);
        info.put("commit", commit);
        info.put("startedAt", startedAt);
        info.put("host", hostName());
        info.put("java", System.getProperty("java.version"));
        return info;
    }

    private static String hostName() {
        try {
            return InetAddress.getLocalHost().getHostName();
        } catch (UnknownHostException e) {
            return "unknown";
        }
    }
}
