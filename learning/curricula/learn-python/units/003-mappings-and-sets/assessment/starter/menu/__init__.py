"""Menu catalog, tag indexing, and reporting for the Unit 3 practical."""

from .catalog import Catalog, merge_menus, normalize_dish
from .report import render_catalog, render_tag_summary
from .tags import build_tag_index, dishes_with_all_tags, dishes_with_any_tag

__all__ = [
    "Catalog",
    "build_tag_index",
    "dishes_with_all_tags",
    "dishes_with_any_tag",
    "merge_menus",
    "normalize_dish",
    "render_catalog",
    "render_tag_summary",
]
