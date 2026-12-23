# Guest calls: what you need

In the Studio, a guest joins you from a link, in their browser. Each of you is recorded on your own computer at full quality, and their recording comes to your Mac while you talk.

Your guests need nothing: no account, no app, just the link and Chrome, Safari or Edge. (Firefox can join, but only the call's copy of them is kept.)

You need two free things of your own, set up once:

1. **A LiveKit account.** The call goes through it.
2. **A guest page online.** It's where your guests open the link.

## 1. Make a LiveKit account

1. Go to [cloud.livekit.io](https://cloud.livekit.io), sign up, and make a project. Call it anything.
2. Copy the project's address, at the top of its dashboard. It looks like `wss://your-project.livekit.cloud`.
3. Open the project's **Settings**, then **Keys**, and click **Add new key**. Copy the **API key** and the **API secret**. Keep the secret to yourself: anyone who has it can make calls on your account.

The free plan covers about 10 hours of two-person calls a month (5,000 participant minutes and 50 GB, as of December 2026). Your guest's full-quality recording travels through LiveKit too, so data runs out before minutes. The LiveKit dashboard shows what you've used.

## 2. Put your guest page online

Your guest page is a small web page and one function. It runs on a free [Vercel](https://vercel.com) account and needs nothing after it's set up. You do this once, in Terminal, with [Node](https://nodejs.org) 20 or newer:

```
git clone https://github.com/theopenstudio/opencam
cd opencam/Web
npm ci
node build.mjs
cd dist/vercel
npx vercel deploy --prod --project my-guest-page
```

Put your own name in place of `my-guest-page`: small letters, numbers and dashes. Vercel asks you to sign in the first time. At the end it shows your page's address, like `https://your-site.vercel.app`.

Then, on vercel.com, open that project, go to **Settings**, then **Environment Variables**, and add these three for Production:

| Name | Value |
| --- | --- |
| `LIVEKIT_URL` | your project's address, `wss://your-project.livekit.cloud` |
| `LIVEKIT_API_KEY` | your API key |
| `LIVEKIT_API_SECRET` | your API secret (mark it **Sensitive**) |

Run the last command, `npx vercel deploy --prod --project my-guest-page`, in the same folder again, so the page picks them up.

## 3. Fill in OpenCam

Open **Settings**, then **Calls**:

- **Your name**: what your guest sees on their page. Left empty, it's the first name of your Mac's account.
- **LiveKit address**, **API key**: from step 1.
- **API secret**: paste it and click **Save**. It's kept in your Mac's keychain and never goes in a link.
- **Guest page**: your page's address from step 2.

Now open the **Studio**, click **Invite with a link** in the People panel, and send your guest the link that's copied. Press Record when you're both in. You can also invite someone after you've started recording, and they're recorded from when they join.

## Trying it by yourself first

Do all three steps, then open the link you copied in Chrome on the same Mac. You come in as your own guest. Wear headphones, or the two of you will echo.

OpenCam makes no links until all of Settings, Calls is filled in, the guest page too.

## If a link doesn't work

If OpenCam says **"Set up calls first"**, something in Settings, Calls is still empty.

What your guest sees, and what to do:

- **"This call link isn't set up yet"**: the three variables aren't on Vercel yet, `LIVEKIT_URL` doesn't start with `wss://`, or you didn't deploy again after adding them.
- **"This link does not look right"**: part of the link is missing, or the API secret in OpenCam isn't the same as on Vercel. Make them match, then send a new link.
- **"The call server did not accept this link"**: the address, key and secret on Vercel aren't all from the same LiveKit project. Fix them, deploy again, then send a new link.
- **"This link has expired"**: links last 14 days. Send a new one.

## What stays private

- Your secret is only in your keychain and in your Vercel settings. Links carry a signed code, never the secret.
- The guest page has no ads, cookies or trackers, and nothing of the call is kept on its site.
- Your recording and your guest's are separate files, on your Mac. Nothing is mixed unless you export it that way.
