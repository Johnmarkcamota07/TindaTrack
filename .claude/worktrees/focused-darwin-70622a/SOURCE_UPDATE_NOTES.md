# TindaTrack source update

This update includes:

- Product photos on add/edit, resized before they are stored in the local database. Product cards show a photo or an inventory placeholder. Database backups include the photos.
- Clearer, more compact product form fields and improved scrolling on smaller screens.
- AI response-language preferences saved on the device. The list includes Filipino/Tagalog and Taglish, plus common languages supported by Qwen 2.5.
- Shorter home briefings, a prominent greeting, corrected stock-alert selection icon, and reduced chat composer spacing above the keyboard.
- `PHP` as the visible Philippine peso marker so amounts remain readable when the device font does not contain the peso glyph. Stored currency choice remains Philippine peso.

The ZIP intentionally omits the large `.gguf` model. Keep the model file at
`assets/models/qwen2.5-0.5b-instruct-q4_k_m.gguf` in your project before building;
the expected filename and checksum are documented in `assets/models/README.md`.
