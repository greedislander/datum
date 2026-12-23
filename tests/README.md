# Tests

Headless checks for Datum. From the project root, import once:

```bash
godot --headless --path . --import
```

Then run any test file:

```bash
godot --headless --path . -s res://tests/test_binary_drop.gd
```

A test exits non-zero when a check fails.
`test_performance.gd` prints timings and takes longer.
