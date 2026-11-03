%%raw("import { t } from '@lingui/macro'")

// Pickle Tails support (www.pkuru.com/support): the App Store listing's
// support address. What the app is, how to set it up, common questions and
// how to reach us. One message per paragraph or list item.

open StaticDoc
let t = Lingui.Util.t
let ts = Lingui.UtilString.t

// Check before a release (PrivacyPage has the same address).
let contactEmail = "support@pkuru.com"

@genType @react.component
let make = () =>
  <WaitForMessages>
    {() =>
      <Layout.Container className="max-w-2xl py-6 pb-16 sm:py-10">
        <Util.Helmet>
          <title> {(ts`Pickle Tails support`)->React.string} </title>
          <meta name="description" content={ts`Setting up Pickle Tails at a court, and answers to common questions.`} />
        </Util.Helmet>
        <Title> {t`Pickle Tails support`} </Title>
        <P>
          {t`Pickle Tails turns an iPhone or iPad on a mount into a court camera. It follows the ball, calls where it bounced, keeps rally clips with the ball's trail and, in kiosk mode, hands players their clips by QR code. Everything that looks at the picture runs on the device.`}
        </P>
        <H2> {t`What you need`} </H2>
        <Ul>
          <Li> {t`An iPhone or iPad with iOS 17 or later.`} </Li>
          <Li> {t`A tripod or mount with a view of the whole court, and power for long sessions.`} </Li>
        </Ul>
        <H2> {t`Setting up`} </H2>
        <Ol>
          <Li>
            {t`Mount the device in landscape behind one baseline, high enough to see the whole court up to the far baseline. Zoom in so the court fills the picture rather than sky and fences: the ball needs to be clearly visible.`}
          </Li>
          <Li>
            {t`Court setup: the app suggests the court's corners and line points. Drag any that are off the lines, then confirm. The court is remembered for that camera position, and if the device moves the app asks you to check it again.`}
          </Li>
          <Li>
            {t`Start a session. Clip rally keeps the rally that just happened; Auto-Rallies keeps every rally, or only the hot ones, by itself.`}
          </Li>
          <Li>
            {t`Check call shows the last rally with every bounce marked, and flags close line calls and kitchen faults for review. It flags whenever in doubt: it helps you review a call, it does not replace a referee.`}
          </Li>
          <Li>
            {t`Saved clips lists everything kept. Save puts a clip in Photos and Share opens the share sheet; exports carry the pkuru.com mark and, where the app followed the rally, the ball's trail.`}
          </Li>
          <Li>
            {t`Kiosk mode is for a device left at a court: Settings → Kiosk mode sets a PIN that guards the settings, ending a session, court setup and deleting clips. Each kept clip shows a QR code that opens a page where players can save it for 7 days. Keep the device in the app with iOS Guided Access (Settings → Accessibility → Guided Access, then triple-click the side or top button).`}
          </Li>
        </Ol>
        <H2> {t`Questions`} </H2>
        <P> <strong> {t`The app finds no bounces, or the trail is wrong.`} </strong> </P>
        <P>
          {t`Almost always it is the camera. Check that the whole court is in the picture and that the device has not moved since court setup; zoom in so the ball is not tiny; avoid filming into the sun or in poor light; and redo court setup if any point is off its line.`}
        </P>
        <P> <strong> {t`The app says camera access is off.`} </strong> </P>
        <P> {t`Open the iOS Settings app → Privacy & Security → Camera and allow Pickle Tails.`} </P>
        <P> <strong> {t`Is my video uploaded?`} </strong> </P>
        <P>
          {t`No. Ball, court and player detection run on the device, and video is never sent. Two things can leave the device, both by choice: a few still images to improve the detection, if you allowed it (Settings → Privacy), and rally clips, if the device's operator turned on kiosk mode.`}
        </P>
        <P> <Link to="/privacy"> {t`Read the privacy policy`} </Link> </P>
        <P> <strong> {t`How do I delete my data?`} </strong> </P>
        <P>
          {t`Clips on the device: in Saved clips, or by deleting the app. Kiosk clip links expire after 7 days by themselves. For images sent to improve the detection, or an uploaded clip you want removed sooner, email us.`}
        </P>
        <H2> {t`Contact`} </H2>
        <P>
          {t`Email us at ${contactEmail}. Please include the device model, the iOS version and what you were doing when it went wrong.`}
        </P>
        <P> <Link to="/licences"> {t`Third-party notices`} </Link> </P>
      </Layout.Container>}
  </WaitForMessages>
