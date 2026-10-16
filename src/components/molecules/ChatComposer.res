// The one chat composer: the event form's AI prompt and the private messages
// page type into this. One line tall, it grows with the text up to a few
// lines, then scrolls. Enter sends and Shift+Enter breaks a line, except
// while an IME (Japanese, Chinese, Korean) is composing, where Enter confirms
// the candidate; Cmd/Ctrl+Enter always sends. The send button and the
// textarea share one bordered box with the app's green focus ring. No form
// of its own, so a page may wrap it in one (MessageThread does).
%%raw("import { t } from '@lingui/macro'")

// Measuring needs the real element, so the growth is plain JS: collapse,
// then take the content height up to the cap, scrolling past it.
let autoGrow: (Dom.element, int) => unit = %raw(`function (el, maxPx) {
  el.style.height = "auto"
  el.style.height = Math.min(el.scrollHeight, maxPx) + "px"
  el.style.overflowY = el.scrollHeight > maxPx ? "auto" : "hidden"
}`)

@react.component
let make = (
  ~id: string,
  // The field's accessible name (visually hidden).
  ~label: string,
  ~value: string,
  ~onChange: string => unit,
  ~onSend: unit => unit,
  ~canSend: bool,
  ~placeholder: string,
  // The send button's accessible name; it shows an arrow, or a spinner
  // while `busy`.
  ~sendLabel: string,
  ~busy: bool=false,
  ~disabled: bool=false,
  ~maxLength: option<int>=?,
  // How tall the field may grow before it scrolls: about six lines.
  ~maxHeightPx: int=160,
) => {
  let fieldRef = React.useRef(Nullable.null)
  let isComposingRef = React.useRef(false)

  React.useLayoutEffect1(() => {
    fieldRef.current->Nullable.toOption->Option.forEach(el => autoGrow(el, maxHeightPx))
    None
  }, [value])

  let send = () =>
    if canSend {
      onSend()
    }

  <label className="block min-w-0" htmlFor=id>
    <span className="sr-only"> {label->React.string} </span>
    <div
      className="flex min-w-0 items-end gap-2 rounded-lg border border-gray-200 bg-white p-1.5 transition-colors focus-within:border-[#94c93a] focus-within:ring-2 focus-within:ring-[#bdf25d]/30 dark:border-[#3a3b40] dark:bg-[#222326]">
      <textarea
        id
        ref={ReactDOM.Ref.domRef(fieldRef)}
        rows=1
        value
        ?maxLength
        onChange={e => onChange(ReactEvent.Form.target(e)["value"])}
        onCompositionStart={_ => isComposingRef.current = true}
        onCompositionEnd={_ => isComposingRef.current = false}
        onKeyDown={e => {
          // Some browsers report the IME's Enter only as keyCode 229.
          let composing = isComposingRef.current || e->ReactEvent.Keyboard.keyCode == 229
          let withModifier = e->ReactEvent.Keyboard.metaKey || e->ReactEvent.Keyboard.ctrlKey
          if e->ReactEvent.Keyboard.key == "Enter" {
            if withModifier {
              e->ReactEvent.Keyboard.preventDefault
              send()
            } else if !(e->ReactEvent.Keyboard.shiftKey) && !composing {
              e->ReactEvent.Keyboard.preventDefault
              send()
            }
          }
        }}
        placeholder
        disabled
        className="block w-full min-w-0 flex-1 resize-none border-0 bg-transparent px-2 py-2 text-base leading-5 text-gray-900 outline-none placeholder:text-gray-400 disabled:opacity-60 sm:text-sm dark:text-gray-100 dark:placeholder:text-gray-500"
      />
      <button
        type_="button"
        onClick={_ => send()}
        disabled={!canSend}
        ariaLabel=sendLabel
        className="inline-flex h-9 w-9 flex-shrink-0 items-center justify-center rounded-md bg-[#bdf25d] text-black transition-colors hover:bg-[#aee050] focus:outline-none focus-visible:ring-2 focus-visible:ring-[#94c93a] disabled:cursor-not-allowed disabled:bg-gray-200 disabled:text-gray-400 dark:disabled:bg-[#34353a]">
        {busy
          ? <span
              className="h-4 w-4 animate-spin rounded-full border-2 border-gray-500 border-t-transparent"
            />
          : <Lucide.ArrowUp size=16 strokeWidth=2.5 \"aria-hidden"="true" />}
      </button>
    </div>
  </label>
}
