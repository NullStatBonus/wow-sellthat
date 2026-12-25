package guardrails.g6_10

# Hash the reviewed load sequence, XML, packaged script bytes and MIT notice.
expected := {
    "package": "1fbcc9a9c718add13997dcd1d70d5907873da10a1a816e5062cb54d5a1841c58",
    "generated": true,
    "presentation": [],
    "runtime": [row("21", "newer"), row("20", "matching"), row("21", "newer"), row("2", "older"), row("-", "missing")],
}

row(active, status) := ["LibThatThat-1.0", "20", active, status,
    "b24279a64ba6f6690e9a47c4b396b2594da79d22",
    "517cb28f823a4c9cbe41143477a0baf42ac516fd7bcdf32bcf44358af1716a6d"]

valid if input.g6_10 == expected

deny contains "G6.10: verify embedded files, generated versions, LibStub load order and shared UX" if not valid
