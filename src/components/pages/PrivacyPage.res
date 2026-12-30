%%raw("import { t } from '@lingui/macro'")

// Pickle Tails' privacy policy (www.pkuru.com/privacy): the address the App
// Store listing and the app's Settings → Privacy open. Plain copy, one message
// per paragraph so every locale can be translated; where a translation
// differs, the English applies (said on the page). What it states is the
// app's behaviour in tails apps/PROTOCOL.md (§3 court labels, §5 contact
// crops, §6 QR downloads) — change both together.

open StaticDoc
let t = Lingui.Util.t
let ts = Lingui.UtilString.t

// The operator's details: check before a release.
let contactEmail = "support@pkuru.com"
let effectiveDate = "November 3, 2026"
let trackerUrl = "https://www.pkuru.com/tails"

@genType @react.component
let make = () =>
  <WaitForMessages>
    {() =>
      <Layout.Container className="max-w-2xl py-6 pb-16 sm:py-10">
        <Util.Helmet>
          <title> {(ts`Pickle Tails privacy policy`)->React.string} </title>
          <meta
            name="description"
            content={ts`What the Pickle Tails app does with the camera, what leaves the device, and when.`}
          />
        </Util.Helmet>
        <Title> {t`Pickle Tails privacy policy`} </Title>
        <P> {t`Effective ${effectiveDate}. Pickle Tails is run by pkuru.com (Like.fm, Inc.).`} </P>
        <P>
          {t`Pickle Tails is an iPhone and iPad app that films a pickleball court, follows the ball, calls where it bounced and keeps rally clips. This policy says what the app does with the camera, what leaves your device and when. In short: the video stays on your device unless you choose otherwise, and there are no accounts, no advertising and no analytics.`}
        </P>
        <H2> {t`The video stays on the device`} </H2>
        <P>
          {t`Everything that looks at the camera picture runs on the device itself: finding the ball, the court lines and the players, following them, and working out where the ball bounced. The app does not stream or upload video. The only things that ever leave the device are described below; each is off until you or the device's operator turns it on.`}
        </P>
        <H2> {t`Sound`} </H2>
        <P>
          {t`The app records the sound of the court with the picture, so clips and recordings are heard as well as seen; voices near the device can be in them. Sound is treated as the video is: it stays on the device unless you save or share a clip, or the device's operator turned on kiosk mode, where the clips uploaded carry their sound. You can turn it off in Settings → Sound, or by refusing the app the microphone. The images sent to improve the detection are stills and carry no sound.`}
        </P>
        <H2> {t`Helping improve the detection, if you choose`} </H2>
        <P>
          {t`When you first open the app, it asks whether you want to help improve its ball and court detection. You can change your answer at any time in Settings → Privacy. If you say yes, the app sends two kinds of still images to our tracker service at ${trackerUrl}:`}
        </P>
        <Ul>
          <Li>
            {t`Court photos. When you place or correct the court's points during setup, one photo of the court from the camera, with the positions of the points you placed and the camera's lens parameters.`}
          </Li>
          <Li>
            {t`Contact images. After a Check call (or an Auto-Rallies review), for each ball contact the app found: up to nine small crops (256 pixels square at most) around the ball from the frames at that moment, and one copy of the whole frame reduced to 640 pixels wide.`}
          </Li>
        </Ul>
        <P>
          {t`These images can show the court and the people on it. We use them for one purpose: to train and check the models that find the ball, the court and the players. They are stored on our servers with the identifier of your copy of the app's attestation key (see “Proving the app is genuine”), which is how we can find them if you ask us to delete them. We keep them as long as they are needed for training and checking the models. We do not sell them, share them with other companies or use them for advertising.`}
        </P>
        <P>
          {t`If you say no, none of these images are sent and the app works the same. Turning the setting off later also deletes any images still waiting on the device to be sent.`}
        </P>
        <H2> {t`Kiosk mode and QR downloads`} </H2>
        <P>
          {t`Kiosk mode is for a device set up at a court for players to use. The device's operator turns it on in Settings and protects the controls with a PIN. In kiosk mode, every rally clip the app keeps is rendered with the ball's trail and the pkuru.com mark and uploaded to cloud storage (Amazon S3, Tokyo region). Each clip gets a link, shown on the screen as a QR code, which opens a page on pkuru.com where the clip can be watched and saved.`}
        </P>
        <P>
          {t`Anyone who has the link can watch and download the clip until it expires. Clips are deleted automatically 7 days after they are uploaded. A device identifier (derived from the app's attestation key) is stored with each clip; no names or other personal details are attached. If you play at a court with a Pickle Tails kiosk, its operator chose to turn this on: ask them if you do not want your rally shared. Outside kiosk mode, no clip is uploaded.`}
        </P>
        <H2> {t`Proving the app is genuine`} </H2>
        <P>
          {t`Before the app talks to our service, it proves that it is a genuine copy of Pickle Tails with Apple's App Attest. Our service keeps the identifier and public key of the attestation key Apple issued to your copy of the app, and a counter. This identifier is not linked to your Apple ID, your name or anything else about you; it only lets the service recognise a copy of the app it has seen before.`}
        </P>
        <H2> {t`What we do not do`} </H2>
        <Ul>
          <Li> {t`No accounts and no sign-in.`} </Li>
          <Li> {t`No advertising and no advertising identifier.`} </Li>
          <Li> {t`No analytics or usage tracking in the app.`} </Li>
          <Li> {t`No tracking across other apps or websites.`} </Li>
          <Li> {t`No selling of data.`} </Li>
        </Ul>
        <H2> {t`Photos and saved videos`} </H2>
        <P>
          {t`The app adds to your photo library only when you tap Save on a clip; it never reads your library. Playing a saved video uses the system's picker, so the app sees only the video you choose.`}
        </P>
        <H2> {t`On your device`} </H2>
        <P>
          {t`Clips, court setups and settings are stored on the device and stay there until you delete them, in Saved clips or by deleting the app.`}
        </P>
        <H2> {t`Server logs`} </H2>
        <P>
          {t`When the app or a clip page talks to our servers, the servers keep ordinary request logs (the time, the network address the request came from and what was asked for) for a short time, to keep the service running and to find faults.`}
        </P>
        <H2> {t`Children`} </H2>
        <P>
          {t`Pickle Tails is not directed at children, and we do not knowingly collect personal information from children.`}
        </P>
        <H2> {t`Your choices and rights`} </H2>
        <Ul>
          <Li> {t`Turn the detection images off at any time in Settings → Privacy.`} </Li>
          <Li> {t`Delete clips on the device in Saved clips.`} </Li>
          <Li> {t`Clip links from kiosk mode expire after 7 days by themselves.`} </Li>
          <Li>
            {t`To have images or an uploaded clip deleted from our servers, or to use any other right you have over your data where you live (such as access, correction or objection), email ${contactEmail}. For a clip, send its link; for images, tell us roughly when and where they were taken.`}
          </Li>
        </Ul>
        <H2> {t`Changes to this policy`} </H2>
        <P>
          {t`Any change will be posted on this page with a new effective date. This policy is written in English; where a translation differs, the English text applies.`}
        </P>
        <H2> {t`Contact`} </H2>
        <P> {t`pkuru.com is run by Like.fm, Inc.`} </P>
        <P>
          <a href={"mailto:" ++ contactEmail} className="underline underline-offset-2">
            {contactEmail->React.string}
          </a>
        </P>
      </Layout.Container>}
  </WaitForMessages>
