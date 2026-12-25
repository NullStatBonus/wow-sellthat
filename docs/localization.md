# Localization

SellThat ships in English, German, French, Spanish, Russian and Simplified Chinese. Each language is one file in `SellThat/Locales/`. Item names come from the game.

## Add or change a sentence

1. Write `L["The whole English sentence"]` in the code. Do not join sentences or use a variable as the key.
2. Add the sentence to `enUS.lua` and to every other file in `SellThat/Locales/`.
3. Run `make test-fast FOCUS=locale`.

The test fails when a key is missing or unused, when a language does not have every key, or when the placeholders do not match.

## Rules for translators

- Keep each `%s`, `%d` and `%%` in the same order as the English.
- Do not use a raw `|` character.
- Translate the whole sentence. Keep slash commands and addon names in English.

## Add a language

1. Copy `enUS.lua` to `SellThat/Locales/<locale>.lua`. Use the header of `deDE.lua` and change its locale code.
2. Translate every value.
3. List the file after the other languages in `SellThat_Vanilla.toc` and `SellThat_Camelot.toc`.
4. Add the locale to `tests/test_locale.lua` and run `make test check`.
