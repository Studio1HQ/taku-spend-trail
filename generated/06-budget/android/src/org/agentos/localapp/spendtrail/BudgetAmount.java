package org.agentos.localapp.spendtrail;

import java.math.BigDecimal;

final class BudgetAmount {
    static final String PATTERN = "([0-9]+([.][0-9]{1,2})?|[.][0-9]{1,2})";
    private BudgetAmount() {}

    static long parseUsdCents(String input) {
        String amount = input.trim();
        if (!amount.matches(PATTERN)) {
            throw new IllegalArgumentException("Enter a positive USD amount with up to two decimals.");
        }
        try {
            BigDecimal dollars = new BigDecimal(amount);
            if (dollars.signum() <= 0) throw new IllegalArgumentException("Budget must be above zero.");
            return dollars.movePointRight(2).longValueExact();
        } catch (ArithmeticException e) {
            throw new IllegalArgumentException("Budget is too large.", e);
        }
    }
}
