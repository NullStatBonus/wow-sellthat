package guardrails.g6_10

# Hash the reviewed load sequence, XML, packaged script bytes and MIT notice.
expected := {
    "package": "a42bfa54a224a87bc031cebc9de283b06d3ab4285fc128165362113f6f87e587",
    "generated": true,
    "presentation": [],
    "runtime": [row("22", "newer"), row("21", "matching"), row("22", "newer"), row("2", "older"), row("-", "missing")],
}

row(active, status) := ["LibThatThat-1.0", "21", active, status,
    "2868f3500c24a45bf3325809611cee1a9c581f17",
    "dfe099cb028ce00de70d0a030cbb705d3908d2154b1603730e9826d5950b33a7"]

valid if input.g6_10 == expected

deny contains "G6.10: verify embedded files, generated versions, LibStub load order and shared UX" if not valid
