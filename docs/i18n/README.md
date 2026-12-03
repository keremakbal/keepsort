# Reviewing the app's texts

All user-visible texts live in `App/Keepsort/Localizable.xcstrings`. For review, `docs/i18n/translations.json` holds every key with its English and Turkish text, a `where` hint and its placeholders.

1. Edit only the `en` and `tr` values in `translations.json`. Keep placeholders (`%lld` number, `%@` text; `%1$@` style if the order must change). Do not rename keys. Plural keys: `en` needs `one` and `other`, `tr` needs `other`.
2. `scripts/i18n.py import` checks keys, placeholders and plural forms, then writes the catalog. On any error nothing is written.
3. `scripts/i18n.py export` regenerates the JSON from the catalog (do this after the catalog changes in code).
4. Run the app tests (`LocalizationTests`), and follow the glossary in `docs/i18n-glossary.md`.
