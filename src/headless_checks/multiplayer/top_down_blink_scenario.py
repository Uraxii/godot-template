"""The host alone decides a Blink, and a late joiner sees only its result."""

SCENE = "res://headless_checks/multiplayer/top_down/top_down_blink_check.tscn"
ROLES = ("host", "client", "late_client")
START_MARKERS = ("Top Down host ready", "Top Down ready for late_client")
REPORT_PREFIX = "Top Down PASS: "
RESULTS = {
    "host": (
        "valid Blink accepted",
        "blocked Blink refused without moving or spending",
    ),
    "client": (
        "converged on the valid Blink",
        "blocked Blink did not move or spend",
    ),
    "late_client": ("late join has the post-Blink state and no old cues",),
}
