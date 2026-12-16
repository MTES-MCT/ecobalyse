from typing import Any


def activities_processes_sort_key(entry: dict[str, Any]) -> tuple[str]:
    return (
        entry.get("source", ""),
        entry.get("activityName", ""),
        entry.get("location"),
        entry.get("alias") or "",
        entry.get("displayName", ""),
    )  # ty: ignore[invalid-explicit-return]


def components_and_examples_sort_key(entry: dict[str, Any]) -> tuple[str]:
    return (entry.get("category", ""), entry["name"])  # ty: ignore[invalid-explicit-return]
