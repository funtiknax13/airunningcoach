"""Read authenticated provider response into analytics fields; never grant access."""
from decimal import Decimal, InvalidOperation


def observe(row, provider):
    try:
        amount = Decimal(str(provider.amount.value))
        currency = str(provider.amount.currency)
        if not amount.is_finite() or amount < 0 or len(currency) != 3 or not currency.isalpha():
            return
        cents = amount * 100
        if cents != cents.to_integral_value():
            return
        if cents > 2147483647 or not __import__('re').fullmatch(r'[A-Z]{3}', currency.upper()):
            return
        row.verified_amount_kopecks = int(cents)
        row.verified_currency = currency.upper()
        test = getattr(provider, 'test', None)
        row.provider_test = test if isinstance(test, bool) else None
        row.amount_origin = 'provider'
        row.verification_category = ('provider_test' if row.provider_test else
            'amount_mismatch' if currency.upper() != 'RUB' or int(cents) != row.amount * 100 else
            'provider_confirmed' if row.provider_test is False else 'provider_test_unknown')
    except Exception:
        # Metadata loss must not alter existing payment/entitlement behavior.
        return
