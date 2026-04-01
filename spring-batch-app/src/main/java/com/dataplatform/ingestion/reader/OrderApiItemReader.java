package com.dataplatform.ingestion.reader;

import com.dataplatform.ingestion.model.Order;
import com.fasterxml.jackson.core.type.TypeReference;
import com.fasterxml.jackson.databind.ObjectMapper;
import lombok.extern.slf4j.Slf4j;
import org.springframework.batch.item.ItemReader;
import org.springframework.batch.item.NonTransientResourceException;
import org.springframework.batch.item.ParseException;
import org.springframework.batch.item.UnexpectedInputException;
import org.springframework.web.reactive.function.client.WebClient;
import reactor.core.publisher.Mono;

import java.time.Duration;
import java.time.Instant;
import java.util.ArrayDeque;
import java.util.List;
import java.util.Map;
import java.util.Queue;

/**
 * Reads orders from a paginated REST API using an incremental watermark.
 *
 * <p>The reader fetches one page at a time and buffers items in memory.
 * The watermark (last_updated_at) is passed as a query parameter so that
 * only records modified since the last run are returned.
 *
 * <p>Thread-safety: this reader is NOT thread-safe by design.
 * If parallel steps are used, each step partition must have its own reader instance.
 */
@Slf4j
public class OrderApiItemReader implements ItemReader<Order> {

    private final WebClient webClient;
    private final ObjectMapper objectMapper;
    private final Instant watermark;
    private final int pageSize;
    private final int timeoutSeconds;

    private final Queue<Order> buffer = new ArrayDeque<>();
    private int currentPage = 0;
    private boolean exhausted = false;

    public OrderApiItemReader(
            WebClient webClient,
            ObjectMapper objectMapper,
            Instant watermark,
            int pageSize,
            int timeoutSeconds) {
        this.webClient = webClient;
        this.objectMapper = objectMapper;
        this.watermark = watermark;
        this.pageSize = pageSize;
        this.timeoutSeconds = timeoutSeconds;
    }

    @Override
    public Order read()
            throws Exception, UnexpectedInputException, ParseException, NonTransientResourceException {

        if (buffer.isEmpty() && !exhausted) {
            fetchNextPage();
        }

        return buffer.poll();  // returns null when buffer is empty — signals end-of-data to Spring Batch
    }

    private void fetchNextPage() {
        log.debug("Fetching orders page={} watermark={}", currentPage, watermark);

        String responseBody = webClient.get()
                .uri(uriBuilder -> uriBuilder
                        .path("/v1/orders")
                        .queryParam("updated_since", watermark.toString())
                        .queryParam("page", currentPage)
                        .queryParam("page_size", pageSize)
                        .build())
                .retrieve()
                .onStatus(
                        status -> status.is4xxClientError() || status.is5xxServerError(),
                        response -> response.bodyToMono(String.class)
                                .flatMap(body -> Mono.error(
                                        new RuntimeException("API error " + response.statusCode() + ": " + body))))
                .bodyToMono(String.class)
                .timeout(Duration.ofSeconds(timeoutSeconds))
                .block();

        try {
            Map<String, Object> response = objectMapper.readValue(
                    responseBody, new TypeReference<>() {});

            @SuppressWarnings("unchecked")
            List<Order> orders = objectMapper.convertValue(
                    response.get("data"), new TypeReference<List<Order>>() {});

            if (orders == null || orders.isEmpty()) {
                exhausted = true;
                log.info("No more orders to fetch after page {}", currentPage);
                return;
            }

            buffer.addAll(orders);
            currentPage++;

            Boolean hasMore = (Boolean) response.getOrDefault("has_more", false);
            if (Boolean.FALSE.equals(hasMore)) {
                exhausted = true;
            }

            log.debug("Buffered {} orders from page {}, has_more={}", orders.size(), currentPage - 1, hasMore);

        } catch (Exception e) {
            throw new RuntimeException("Failed to parse orders API response", e);
        }
    }
}
