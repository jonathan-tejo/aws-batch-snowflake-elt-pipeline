package com.dataplatform.ingestion.config;

import lombok.extern.slf4j.Slf4j;
import org.springframework.batch.core.Job;
import org.springframework.batch.core.JobParameters;
import org.springframework.batch.core.JobParametersBuilder;
import org.springframework.batch.core.launch.JobLauncher;
import org.springframework.boot.CommandLineRunner;
import org.springframework.boot.SpringApplication;
import org.springframework.boot.autoconfigure.SpringBootApplication;
import org.springframework.context.annotation.Bean;

@Slf4j
@SpringBootApplication(scanBasePackages = "com.dataplatform.ingestion")
public class IngestionApplication {

    public static void main(String[] args) {
        System.exit(SpringApplication.exit(SpringApplication.run(IngestionApplication.class, args)));
    }

    /**
     * Launches the batch job on startup and exits with the job's exit code.
     * The unique timestamp parameter ensures Spring Batch allows re-runs
     * without treating them as restarts of a previously completed job.
     */
    @Bean
    public CommandLineRunner runJob(JobLauncher jobLauncher, Job orderIngestionJob) {
        return args -> {
            JobParameters params = new JobParametersBuilder()
                    .addLong("run.timestamp", System.currentTimeMillis())
                    .toJobParameters();

            var execution = jobLauncher.run(orderIngestionJob, params);
            log.info("Job finished with status: {}", execution.getStatus());

            if (execution.getStatus().isUnsuccessful()) {
                throw new RuntimeException("Job failed: " + execution.getStatus());
            }
        };
    }
}
