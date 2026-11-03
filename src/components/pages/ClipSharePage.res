%%raw("import { t } from '@lingui/macro'")

// The page a court kiosk clip's QR code opens (www.pkuru.com/c/<share id>;
// dinkhunt apps/PROTOCOL.md §6): the clip, and Save — the phone's share sheet
// (Save Video) where the browser can share a file, a download otherwise. The
// clip's links come from the kiosk tracker, signed afresh on each visit
// (GET /tails/v1/clips/<id>). The clip is fetched once and played from memory
// (the share sheet needs the file itself); where that fetch is refused, the
// player streams the link and Save downloads it.

@module("react-router-dom")
external useLoaderData: unit => WaitForMessages.data<string> = "useLoaderData"

type links = {video: string, save: string, name: string, lifetimeDays: int}

type response
type blob
type file
@val external fetch: string => promise<response> = "fetch"
@get external ok: response => bool = "ok"
@send external links: response => promise<links> = "json"
@send external blob: response => promise<blob> = "blob"
@new external makeFile: (array<blob>, string, {"type": string}) => file = "File"
@scope("URL") @val external createObjectURL: file => string = "createObjectURL"
@scope("URL") @val external revokeObjectURL: string => unit = "revokeObjectURL"
@val external encodeURIComponent: string => string = "encodeURIComponent"

// The file to the share sheet, inside the tap: false where the browser cannot
// share files (nothing is shared).
let shareFile: file => promise<bool> = %raw(`async (file) => {
  if (!navigator.canShare || !navigator.canShare({ files: [file] })) return false;
  try { await navigator.share({ files: [file] }); } catch (e) {}
  return true;
}`)
let download: string => unit = %raw(`(url) => { window.location.href = url; }`)

// The clip, once its links are in: from memory, or streamed (no file to share).
type clip = {links: links, file: option<file>, src: string}
type state = Loading | Ready(clip) | Gone

type fetched = Fetched(file) | Missing | Unfetchable

let t = Lingui.Util.t

@genType @react.component
let make = () => {
  let {data: shareId} = useLoaderData()
  let (state, setState) = React.useState(() => Loading)
  // Try again: the clip may still have been uploading.
  let (attempt, setAttempt) = React.useState(() => 0)
  React.useEffect2(() => {
    let cancelled = ref(false)
    let objectUrl = ref(None)
    setState(_ => Loading)
    let run = async () => {
      let found = try {
        let reply = await fetch("/tails/v1/clips/" ++ encodeURIComponent(shareId))
        reply->ok ? Some(await reply->links) : None
      } catch {
      | _ => None
      }
      switch found {
      | None => !cancelled.contents ? setState(_ => Gone) : ()
      | Some(links) => {
          let fetched = try {
            let response = await fetch(links.video)
            response->ok
              ? Fetched(makeFile([await response->blob], links.name, {"type": "video/mp4"}))
              : Missing
          } catch {
          | _ => Unfetchable
          }
          if !cancelled.contents {
            setState(_ =>
              switch fetched {
              | Fetched(file) => {
                  let src = createObjectURL(file)
                  objectUrl := Some(src)
                  Ready({links, file: Some(file), src})
                }
              | Unfetchable => Ready({links, file: None, src: links.video})
              | Missing => Gone
              }
            )
          }
        }
      }
    }
    run()->ignore
    Some(
      () => {
        cancelled := true
        objectUrl.contents->Option.forEach(revokeObjectURL)
      },
    )
  }, (shareId, attempt))

  let save = (clip: clip) =>
    switch clip.file {
    | Some(file) => {
        let run = async () =>
          if !(await shareFile(file)) {
            download(clip.links.save)
          }
        run()->ignore
      }
    | None => download(clip.links.save)
    }

  <WaitForMessages>
    {() =>
      <Layout.Container className="max-w-2xl py-6 sm:py-10">
        <h1 className="text-2xl font-semibold tracking-tight text-gray-900 sm:text-3xl">
          {t`Your rally clip`}
        </h1>
        {switch state {
        | Loading =>
          <div
            ariaLive=#polite
            className="mt-4 flex aspect-video w-full items-center justify-center rounded-2xl bg-gray-900 text-sm font-medium text-gray-300">
            {t`Loading your clip…`}
          </div>
        | Ready(clip) =>
          <>
            <video
              src=clip.src
              controls=true
              playsInline=true
              preload="auto"
              onError={_ => setState(_ => Gone)}
              className="mt-4 aspect-video w-full rounded-2xl bg-black"
            />
            <Button.Button color=#"dark/zinc" className="mt-4 w-full" onClick={_ => save(clip)}>
              {t`Save video`}
            </Button.Button>
            <p className="mt-4 text-sm text-gray-600">
              {t`From a pkuru.com court kiosk. This link works for ${clip.links.lifetimeDays->Int.toString} days.`}
            </p>
          </>
        | Gone =>
          <div role="alert" className="mt-4 rounded-2xl bg-gray-50 p-5 ring-1 ring-gray-200">
            <p className="text-gray-900">
              {t`This clip isn't here. It may still be uploading (try again in a minute), or its days are up.`}
            </p>
            <Button.Button
              color=#"dark/zinc" className="mt-4" onClick={_ => setAttempt(previous => previous + 1)}>
              {t`Try again`}
            </Button.Button>
          </div>
        }}
      </Layout.Container>}
  </WaitForMessages>
}
