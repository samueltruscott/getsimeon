"""Course Context Builder.

Reads a Canvas course export (from the Simeon extension, or SuperCanvas) and writes a new,
enriched Obsidian vault:
extracted file content, LLM summaries/concepts, conceptual cross-links, and an
AI-ready course primer. Local-only (Ollama); the source is never mutated.

Part of Simeon: the Mac app in ../mac-app drives it.
"""

__version__ = "0.1.0"
