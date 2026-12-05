# Bundled on-device model

- Model: Qwen2.5-0.5B-Instruct-GGUF, Q4_K_M
- File: `qwen2.5-0.5b-instruct-q4_k_m.gguf`
- Size: 491,400,032 bytes
- SHA-256: `74a4da8c9fdbcd15bd1f6d01d621410d31c6fc00986f5eb687824e7b93d7a9db`
- Source: https://huggingface.co/Qwen/Qwen2.5-0.5B-Instruct-GGUF
- License: Apache-2.0; see [LICENSE](LICENSE)

The model stays on-device. The Android app copies it to private storage on first
use before llama.cpp loads it. Keep the `.gguf` file at this path when replacing
the project source.
