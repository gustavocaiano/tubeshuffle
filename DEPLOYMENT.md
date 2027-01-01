# Deployment Guide

## Vercel (recommended)

This app is designed for low-cost/free deployment on Vercel.

### Required environment variables

- `NEXT_PUBLIC_APP_URL` = your deployed URL
- `APP_ORIGIN` = the same HTTPS origin, without a trailing slash, for browser authentication
- `NEXT_PUBLIC_YOUTUBE_API_MODE` = `proxy` (recommended)
- `YOUTUBE_API_KEY` = server-side YouTube Data API key

### Optional browser mode

If you do not want to use the proxy route:

- `NEXT_PUBLIC_YOUTUBE_API_MODE` = `browser`
- `NEXT_PUBLIC_YOUTUBE_API_KEY` = browser key (must be HTTP-referrer restricted)

### Deploy steps

1. Import repository into Vercel.
2. Configure env vars in Project Settings.
3. Deploy.

### Production domain

1. Add `tubeshuffle.gcaiano.xyz` to the TubeShuffle project on Vercel. Create a DNS-only CNAME in Cloudflare using the value Vercel recommends for that hostname.
2. In [Supabase Auth URL Configuration](https://supabase.com/dashboard/project/rkgbxjwmnlsmguhctguf/auth/url-configuration), set Site URL to `https://tubeshuffle.gcaiano.xyz` and add `https://tubeshuffle.gcaiano.xyz/auth/callback` to the redirect allowlist. Keep the existing `com.tubeshuffle.playbacklab://auth/callback` entry for macOS.
3. Set `NEXT_PUBLIC_APP_URL` and `APP_ORIGIN` in Production to `https://tubeshuffle.gcaiano.xyz` and deploy. Verify valid HTTPS, the canonical URLs and Google sign-in through the new address.
4. Before retiring the old hostname, export any browser library from its dashboard in the same browser profile. The JSON can be imported in the macOS app. The new website starts with its own local browser storage.

## Verification checklist

- Open home page and dashboard
- Import a YouTube playlist URL
- Shuffle and play videos
- Refresh page and confirm playlists are still present (same browser)
