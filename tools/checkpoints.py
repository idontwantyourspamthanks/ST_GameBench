"""Bounded recovery when a game returns to a known checkpoint."""


def attempt_section(route, label, play, reached, retryable, *, attempts=2):
    """Repeat only a confirmed reset. Never swallow a failed assertion or timeout."""
    if attempts < 1:
        raise ValueError("at least one attempt required")
    for number in range(1, attempts + 1):
        start = route.adapter.observe()
        route.record("attempt", label=label, number=number, state=start)
        end = play(route)
        if reached(end):
            route.record("checkpoint", label=label, state=end)
            return end
        route.require(label + " recovery", number < attempts and retryable(start, end),
                      number=number, start=start, state=end)
