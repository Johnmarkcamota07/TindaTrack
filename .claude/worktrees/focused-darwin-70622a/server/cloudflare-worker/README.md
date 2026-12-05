# TindaTrack Cloudflare AI Worker

This Worker calls Cloudflare Workers AI with its `AI` binding. It has no OpenAI API key and no separate model server to pay for. The default model is SEA-LION, tuned for Southeast Asian languages including Tagalog.

## Deploy on Cloudflare Free

1. Create a free Cloudflare account and enable Workers AI.
2. Install Node.js, then from this directory run `npx wrangler login` and `npx wrangler deploy`.
3. Copy the deployed `https://tindatrack-ai.<your-subdomain>.workers.dev` URL.
4. Build the Android app with `--dart-define=TINDATRACK_AI_BASE_URL=https://tindatrack-ai.<your-subdomain>.workers.dev`.

Workers AI currently includes 10,000 Neurons/day on the Free plan. Requests fail after the free allocation is used and become available again after the daily reset. Do not switch to a paid Workers plan if you need a hard $0 limit. Wrangler local inference also uses the Cloudflare account’s AI quota; use sparingly.

The Worker limits request size, output length, and per-IP request rate. It does not store prompts, but message content is sent to Cloudflare Workers AI. Keep the Worker on the Free plan to avoid paid overage. This public demo endpoint does not authenticate app users; the platform quota is the hard usage limit.
