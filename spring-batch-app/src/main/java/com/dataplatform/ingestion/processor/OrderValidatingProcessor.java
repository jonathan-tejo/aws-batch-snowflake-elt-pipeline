package com.dataplatform.ingestion.processor;

import com.dataplatform.ingestion.model.Order;
import lombok.extern.slf4j.Slf4j;
import org.springframework.batch.item.ItemProcessor;

import java.math.BigDecimal;
import java.util.ArrayList;
import java.util.List;

/**
 * Validates and lightly enriches each order before writing to S3.
 *
 * <p>Invalid records are NOT silently dropped — they throw an exception
 * that triggers the skip/retry policy configured on the step.
 * This ensures data quality issues surface in logs and metrics.
 */
@Slf4j
public class OrderValidatingProcessor implements ItemProcessor<Order, Order> {

    @Override
    public Order process(Order order) {
        List<String> violations = validate(order);

        if (!violations.isEmpty()) {
            String msg = String.format(
                    "Validation failed for order_id=%s: %s",
                    order.getOrderId(), String.join(", ", violations));
            log.warn(msg);
            // Throwing here triggers the step's skip policy (up to skipLimit)
            throw new IllegalArgumentException(msg);
        }

        return normalize(order);
    }

    private List<String> validate(Order order) {
        List<String> violations = new ArrayList<>();

        if (order.getOrderId() == null || order.getOrderId().isBlank()) {
            violations.add("order_id is null or blank");
        }
        if (order.getCustomerId() == null || order.getCustomerId().isBlank()) {
            violations.add("customer_id is null or blank");
        }
        if (order.getCreatedAt() == null) {
            violations.add("created_at is null");
        }
        if (order.getTotalAmount() == null || order.getTotalAmount().compareTo(BigDecimal.ZERO) < 0) {
            violations.add("total_amount is null or negative");
        }
        if (order.getCurrency() == null || order.getCurrency().length() != 3) {
            violations.add("currency must be a 3-character ISO 4217 code");
        }

        return violations;
    }

    private Order normalize(Order order) {
        // Uppercase ISO currency code
        order.setCurrency(order.getCurrency().toUpperCase());

        // Trim string fields
        order.setOrderId(order.getOrderId().strip());
        order.setCustomerId(order.getCustomerId().strip());

        return order;
    }
}
