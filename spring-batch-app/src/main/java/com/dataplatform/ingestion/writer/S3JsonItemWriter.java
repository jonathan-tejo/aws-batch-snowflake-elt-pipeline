package com.dataplatform.ingestion.writer;

import com.fasterxml.jackson.databind.ObjectMapper;
import lombok.extern.slf4j.Slf4j;
import org.springframework.batch.item.Chunk;
import org.springframework.batch.item.ItemWriter;
import software.amazon.awssdk.core.sync.RequestBody;
import software.amazon.awssdk.services.s3.S3Client;
import software.amazon.awssdk.services.s3.model.PutObjectRequest;

import java.nio.charset.StandardCharsets;
import java.time.Instant;
import java.time.ZoneOffset;
import java.time.format.DateTimeFormatter;
import java.util.List;
import java.util.UUID;

/**
 * Writes a chunk of items to S3 as newline-delimited JSON (NDJSON).
 *
 * <p>Each chunk produces a single S3 object with a Hive-style partition key:
 * <pre>
 *   s3://{bucket}/{prefix}/year=YYYY/month=MM/day=DD/{uuid}.json
 * </pre>
 *
 * <p>Using one file per chunk (rather than one per run) keeps individual files
 * reasonably sized and enables parallel writes from future partitioned steps.
 * A {@code _SUCCESS} marker file approach is omitted here for simplicity;
 * for Glue catalog compatibility it can be added to the job listener.
 */
@Slf4j
public class S3JsonItemWriter<T> implements ItemWriter<T> {

    private static final DateTimeFormatter YEAR_FMT  = DateTimeFormatter.ofPattern("yyyy").withZone(ZoneOffset.UTC);
    private static final DateTimeFormatter MONTH_FMT = DateTimeFormatter.ofPattern("MM").withZone(ZoneOffset.UTC);
    private static final DateTimeFormatter DAY_FMT   = DateTimeFormatter.ofPattern("dd").withZone(ZoneOffset.UTC);

    private final S3Client s3Client;
    private final ObjectMapper objectMapper;
    private final String bucket;
    private final String prefix;
    private final Instant partitionDate;

    public S3JsonItemWriter(
            S3Client s3Client,
            ObjectMapper objectMapper,
            String bucket,
            String prefix,
            Instant partitionDate) {
        this.s3Client = s3Client;
        this.objectMapper = objectMapper;
        this.bucket = bucket;
        this.prefix = prefix;
        this.partitionDate = partitionDate;
    }

    @Override
    public void write(Chunk<? extends T> chunk) throws Exception {
        if (chunk.isEmpty()) {
            return;
        }

        String ndjson = serializeToNdjson(chunk.getItems());
        String key    = buildS3Key();
        byte[] bytes  = ndjson.getBytes(StandardCharsets.UTF_8);

        PutObjectRequest request = PutObjectRequest.builder()
                .bucket(bucket)
                .key(key)
                .contentType("application/x-ndjson")
                .contentLength((long) bytes.length)
                .build();

        s3Client.putObject(request, RequestBody.fromBytes(bytes));

        log.info("Wrote {} records to s3://{}/{} ({} bytes)",
                chunk.size(), bucket, key, bytes.length);
    }

    private String serializeToNdjson(List<? extends T> items) throws Exception {
        StringBuilder sb = new StringBuilder();
        for (T item : items) {
            sb.append(objectMapper.writeValueAsString(item));
            sb.append('\n');
        }
        return sb.toString();
    }

    private String buildS3Key() {
        return String.format("%s/year=%s/month=%s/day=%s/%s.json",
                prefix,
                YEAR_FMT.format(partitionDate),
                MONTH_FMT.format(partitionDate),
                DAY_FMT.format(partitionDate),
                UUID.randomUUID());
    }
}
