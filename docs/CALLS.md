# Guest calls: what you need

In the Studio, a guest joins you from a link, in their browser. Each of you is recorded on your own computer at full quality, and their recording comes to your Mac while you talk.

Your guests need nothing: no account, no app, just the link and Chrome, Safari or Edge. (Firefox can join, but only the call's copy of them is kept.)

You need one free thing of your own, set up once: **a LiveKit account**. The call goes through it.

## 1. Make a LiveKit account

1. Go to [cloud.livekit.io](https://cloud.livekit.io), sign up, and make a project. Call it anything.
2. Copy the project's address, at the top of its dashboard. It looks like `wss://your-project.livekit.cloud`.
3. Open the project's **Settings**, then **Keys**, and click **Add new key**. Copy the **API key** and the **API secret**. Keep the secret to yourself: anyone who has it can make calls on your account.

The free plan covers about 7 hours of two-person calls a month, less if you share a moving screen (5,000 participant minutes and 50 GB, as of December 2026). Your guest's full-quality recording travels through LiveKit too, so data runs out before minutes. The LiveKit dashboard shows what you've used.

## 2. Fill in OpenCam

Open **Settings**, then **Calls**. If it says guest calls are off, click **Turn on guest calls**. Then fill in:

- **Your name**: what your guest sees on their page. Left empty, it's the first name of your Mac's account.
- **LiveKit address**, **API key**: from step 1.
- **API secret**: paste it and click **Save**. It's kept in your Mac's keychain and never goes in a link.
- **Guest page**: leave it empty. Your guests open OpenCam's own page.

Now open the **Studio**. Click **New room**, name it, and type your guest's email. **Email link** opens a message with their link in it, in your own mail app, and you send it. Click **Enter room**. Your guest opens the link, types their name and email, and waits until you click **Let in**. Press Record when you're both in. You can also invite someone after you've started recording, and they're recorded from when you let them in.

## During the call

- **Your guest's side**: they pick their camera, mic and speaker before joining, and again with the settings button in the call. While you record, camera and mic are held. When you share a screen they see it too, and pick how it's laid out on their page.
- **Leaving**: click **Leave room** in the Side panel at any time, or quit OpenCam. Your guest's page says the call has ended. If some of their recording is still on its way, it says how much, and asks them to keep the page open until it's done. The room and its links stay, so the same link works next time. **Close Room**, behind the three dots, ends them for good.
- **One guest out**: the three dots on their card, then **Remove**.

If you share a screen, it uses more of LiveKit's free data. If you put your guest page online before December 25, 2026, put it online again (see below). An older page can't open the links rooms make.

## Your own guest page (you don't need this)

With a guest page of your own, links are short, have your address, and don't depend on OpenCam's page being online. It's a small web page and one function, on a free [Vercel](https://vercel.com) account. You do this once, in Terminal, with [Node](https://nodejs.org) 20 or newer:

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

Last, in OpenCam, open **Settings**, then **Calls**, and put your page's address in **Guest page**.

## Trying it by yourself first

Do both steps, then open the link you copied in Chrome on the same Mac. You come in as your own guest. Wear headphones, or the two of you will echo.

OpenCam makes no links until your LiveKit address, key and secret are in Settings, Calls, and guest calls are on.

## If a link doesn't work

If OpenCam says **"Set up calls first"**, something in Settings, Calls is still empty.

What your guest sees, and what to do. The first two are about a guest page of your own:

- **"This call link isn't set up yet"**: the three variables aren't on Vercel yet, `LIVEKIT_URL` doesn't start with `wss://`, or you didn't deploy again after adding them.
- **"This link does not look right"**: part of the link is missing, or the API secret in OpenCam isn't the same as on Vercel. Make them match, then send a new link.
- **"The call server did not accept this link"**: the address, key and secret aren't all from the same LiveKit project. Fix them in Settings, Calls, and on Vercel if you have your own page, then send a new link.
- **"This link has expired"**: links last a year. Send a new one.
- **"This link is for someone else"**: they typed another email than the one you invited. They should use that one, or you invite the other.
- **"This room is closed"**: you closed or deleted the room. Invite them to another one.

## What stays private

- Your secret is only in your keychain, and in your Vercel settings if you have your own page. No link ever has it.
- With OpenCam's page, the link carries your guest's pass, after a `#`. Browsers don't send that part to the site, so the page's site never gets it. The pass opens that one room, for one guest, until you close the room or a year has gone by, and only lets them wait at its door until you let them in.
- Their email isn't in the link and isn't sent through the call. Their page and OpenCam compare a code made from it. It isn't proof of who they are: look at who is waiting before you click Let in.
- The guest page has no ads, cookies or trackers, and nothing of the call is kept on its site. The call goes from your guest's browser to your LiveKit account.
- Your recording and your guest's are separate files, on your Mac. Nothing is mixed unless you export it that way.
