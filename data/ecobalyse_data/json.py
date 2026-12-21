from typing import Any


def activities_processes_sort_key(entry: dict[str, Any]) -> tuple[str | None, ...]:
    return (
        entry.get("source", ""),
        entry.get("activityName", ""),
        entry.get("location") or "",
        entry.get("alias") or "",
        entry.get("displayName", ""),
    )


def components_and_examples_sort_key(entry: dict[str, Any]) -> tuple[str, ...]:
    return (entry.get("category") or "", entry["name"])
