# ─── Build stage ─────────────────────────────────────────────────────────────
FROM maven:3.9.6-eclipse-temurin-17 AS builder

WORKDIR /build

# Cache dependencies separately from source code
COPY pom.xml .
RUN mvn dependency:go-offline -q

COPY src ./src
RUN mvn package -DskipTests -q

# ─── Runtime stage ────────────────────────────────────────────────────────────
# Use distroless for minimal attack surface — no shell, no package manager
FROM gcr.io/distroless/java17-debian12:nonroot

WORKDIR /app

COPY --from=builder /build/target/ecommerce-ingestion-*.jar app.jar

# AWS Batch injects environment variables for credentials via the task role,
# so no credentials are baked into the image.
ENV SPRING_PROFILES_ACTIVE=aws

ENTRYPOINT ["java", "-Xmx1536m", "-XX:+UseContainerSupport", "-jar", "app.jar"]
