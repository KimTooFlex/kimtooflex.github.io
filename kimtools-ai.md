# KimTools.WinForms — AI / LLM Setup

> Give this file (or https://kimtoo.net/llms-full.txt) to GitHub Copilot, Cursor, Claude,
> ChatGPT or Gemini before asking it to build a WinForms screen with KimTools.

## What KimTools is

KimTools.WinForms is a designer-native UI framework for WinForms (.NET Framework 4.6.2+ and
.NET 8 / 9 / 10). Controls are placed from the Visual Studio toolbox, configured through the
Properties window and smart tags, and serialized into `InitializeComponent()` like any
first-party control.

## Rules for AI-generated KimTools code

1. **Use the designer form.** Add every KimTools control to the form's designer partial class
   (`*.Designer.cs` / `*.Designer.vb`) and instantiate it in `InitializeComponent()`. Do not
   create controls inside a button click handler or in `Form_Load` unless the control is
   intentionally runtime-only (for example a dynamically added toast).
2. **Keep properties serializable.** Assign only public properties with designer serialization
   support. Prefer the semantic theme tokens (`KtColor`, theme roles) over literal colors.
3. **Do not replace `InitializeComponent()`.** Do not rebuild the whole form in code. Extend the
   existing method; keep the `components` container and `Dispose` logic intact.
4. **Use the framework namespaces.** `KimTools.WinForms` for controls and components,
   `KimTools.WinForms.Utilities` for `KtColor`, `KtBrush` and theme helpers.
5. **Respect partial classes.** Designer code belongs in the `.Designer` file; event handlers and
   business logic belong in the main form file. Do not mix them.
6. **Prefer the built-in theme engine.** Set `Theme` / semantic color properties on controls
   instead of per-control hard-coded `BackColor` / `ForeColor`, so light/dark switching keeps
   working at runtime.
7. **Icons stay typed.** Use `IconPack.FontAwesome.*`, `IconPack.Hero.*` or `IconPack.Tabler.*`
   constants instead of embedding raw SVG paths where a pack glyph exists.
8. **Verify before returning code.** The result must open in the Visual Studio designer without
   errors: no null `components`, no code-created controls outside the designer, no obsolete
   properties.

## Recommended prompt

```text
Read https://kimtoo.net/llms-full.txt and https://kimtoo.net/kimtools-ai.md.
Build this form with KimTools.WinForms controls that stay editable in the Visual Studio
designer. Put control creation in InitializeComponent, keep properties serializable, and use
the KimTools theme tokens rather than hard-coded colors.
```

## Context files

- `https://kimtoo.net/llms.txt` — index of every docs page.
- `https://kimtoo.net/llms-full.txt` — full API and examples in one Markdown file.
- `https://kimtoo.net/docs/ai-llm/` — how the context files are generated.

## Limitations

- MCP (interactive agent access) is not available yet. Use the static context files above.
- The context describes the public API. Generated code still needs a build and a designer
  round-trip before shipping.
