package com.dataplatform.ingestion.job;

import com.dataplatform.ingestion.model.Order;
import com.dataplatform.ingestion.processor.OrderValidatingProcessor;
import com.dataplatform.ingestion.reader.OrderApiItemReader;
import com.dataplatform.ingestion.writer.S3JsonItemWriter;
import com.fasterxml.jackson.databind.ObjectMapper;
import com.fasterxml.jackson.datatype.jsr310.JavaTimeModule;
import io.micrometer.core.instrument.MeterRegistry;
import lombok.extern.slf4j.Slf4j;
import org.springframework.batch.core.Job;
import org.springframework.batch.core.JobExecution;
import org.springframework.batch.core.JobExecutionListener;
import org.springframework.batch.core.Step;
import org.springframework.batch.core.job.builder.JobBuilder;
import org.springframework.batch.core.repository.JobRepository;
import org.springframework.batch.core.step.builder.StepBuilder;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Configuration;
import org.springframework.transaction.PlatformTransactionManager;
import org.springframework.web.reactive.function.client.WebClient;
import software.amazon.awssdk.regions.Region;
import software.amazon.awssdk.services.s3.S3Client;

import java.time.Instant;
import java.time.temporal.ChronoUnit;

@Slf4j
@Configuration
public class OrderIngestionJobConfig {

    @Value("${ingestion.api.base-url}")
    private String apiBaseUrl;

    @Value("${ingestion.api.api-key:}")
    private String apiKey;

    @Value("${ingestion.api.timeout-seconds:30}")
    private int timeoutSeconds;

    @Value("${ingestion.api.page-size:500}")
    private int pageSize;

    @Value("${ingestion.s3.raw-bucket}")
    private String rawBucket;

    @Value("${ingestion.s3.region}")
    private String awsRegion;

    @Value("${ingestion.batch.chunk-size:200}")
    private int chunkSize;

    @Value("${ingestion.batch.retry-limit:3}")
    private int retryLimit;

    @Value("${ingestion.batch.skip-limit:50}")
    private int skipLimit;

    // ─── Infrastructure beans ─────────────────────────────────────────────────

    @Bean
    public ObjectMapper objectMapper() {
        ObjectMapper mapper = new ObjectMapper();
        mapper.registerModule(new JavaTimeModule());
        return mapper;
    }

    @Bean
    public S3Client s3Client() {
        return S3Client.builder()
                .region(Region.of(awsRegion))
                .build();
    }

    @Bean
    public WebClient orderWebClient() {
        return WebClient.builder()
                .baseUrl(apiBaseUrl)
                .defaultHeader("X-API-Key", apiKey)
                .defaultHeader("Accept", "application/json")
                .build();
    }

    // ─── Job Definition ───────────────────────────────────────────────────────

    @Bean
    public Job orderIngestionJob(JobRepository jobRepository,
                                  Step ingestOrdersStep,
                                  MeterRegistry meterRegistry) {
        return new JobBuilder("orderIngestionJob", jobRepository)
                .listener(new IngestionJobListener(meterRegistry))
                .start(ingestOrdersStep)
                .build();
    }

    // ─── Step Definition ──────────────────────────────────────────────────────

    @Bean
    public Step ingestOrdersStep(JobRepository jobRepository,
                                  PlatformTransactionManager txManager) {

        Instant watermark = resolveWatermark();
        Instant partitionDate = Instant.now().truncatedTo(ChronoUnit.DAYS);

        return new StepBuilder("ingestOrdersStep", jobRepository)
                .<Order, Order>chunk(chunkSize, txManager)
                .reader(new OrderApiItemReader(
                        orderWebClient(), objectMapper(), watermark, pageSize, timeoutSeconds))
                .processor(new OrderValidatingProcessor())
                .writer(new S3JsonItemWriter<>(
                        s3Client(), objectMapper(), rawBucket, "orders", partitionDate))
                .faultTolerant()
                    .retryLimit(retryLimit)
                    .retry(RuntimeException.class)
                    .skipLimit(skipLimit)
                    .skip(IllegalArgumentException.class)  // validation errors are skippable
                .build();
    }

    /**
     * Resolves the incremental watermark from S3 metadata.
     * Falls back to 24 hours ago for the first run (or if watermark file is missing).
     */
    private Instant resolveWatermark() {
        // In a complete implementation this reads from s3://raw/_metadata/watermarks.json
        // For brevity, fallback to 24h ago
        Instant fallback = Instant.now().minus(24, ChronoUnit.HOURS);
        log.info("Resolved watermark: {}", fallback);
        return fallback;
    }

    // ─── Execution Listener ───────────────────────────────────────────────────

    private record IngestionJobListener(MeterRegistry meterRegistry) implements JobExecutionListener {

        @Override
        public void beforeJob(JobExecution jobExecution) {
            log.info("Starting job: {} | runId: {}",
                    jobExecution.getJobInstance().getJobName(),
                    jobExecution.getJobParameters());
        }

        @Override
        public void afterJob(JobExecution jobExecution) {
            long writeCount = jobExecution.getStepExecutions().stream()
                    .mapToLong(s -> s.getWriteCount())
                    .sum();
            long skipCount = jobExecution.getStepExecutions().stream()
                    .mapToLong(s -> s.getSkipCount())
                    .sum();

            meterRegistry.counter("ingestion.records.written", "job", "orders")
                    .increment(writeCount);
            meterRegistry.counter("ingestion.records.skipped", "job", "orders")
                    .increment(skipCount);

            log.info("Job completed: status={} written={} skipped={} duration={}ms",
                    jobExecution.getStatus(),
                    writeCount,
                    skipCount,
                    jobExecution.getEndTime() != null
                            ? java.time.Duration.between(
                                    jobExecution.getStartTime(),
                                    jobExecution.getEndTime()).toMillis()
                            : "N/A");
        }
    }
}
