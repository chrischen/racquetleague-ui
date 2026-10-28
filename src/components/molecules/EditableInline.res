%%raw("import { t } from '@lingui/macro'")
open Lingui.Util

// The chrome for a UseEditable field that sits inside a card rather than
// being one: a title, a count, a row of tags. While the page's edit mode is
// on it gets the dashed outline and "Edit" pill EditableSection draws for a
// whole card; the open editor takes its place with Cancel and Save.
//
// Callers render their own markup in the Display state (a heading stays a
// heading). In the Editable state the field is a <button>, so `children`
// must be phrasing content (spans, text) with nothing interactive inside.

@react.component
let make = (
  ~state: UseEditable.state,
  // Accessible name for the click-to-edit field, e.g. "Edit event title".
  ~editLabel: string,
  ~saveLabel: React.element,
  ~onStartEditing: unit => unit,
  ~onCancel: unit => unit,
  ~onCommit: unit => unit,
  // The editor, shown in the Editing state in place of `children`.
  ~editor: React.element,
  // What the field shows in the Display state.
  ~display: React.element,
  // Placement and width (e.g. "w-full"); the field is as wide as its
  // content otherwise.
  ~className: string="",
  ~children: React.element,
) =>
  switch state {
  | UseEditable.Display => display
  | UseEditable.Editable =>
    <button
      type_="button"
      onClick={_ => onStartEditing()}
      ariaLabel=editLabel
      className={Util.cx([
        "group relative block rounded-lg border-2 border-dashed border-[#94c93a]/70 px-2.5 py-2 text-left transition-colors hover:border-[#94c93a] hover:bg-[#bdf25d]/[0.07] focus:outline-none focus-visible:ring-2 focus-visible:ring-[#94c93a] focus-visible:ring-offset-2 dark:hover:bg-[#bdf25d]/[0.06]",
        className,
      ])}>
      <span
        className="absolute -top-2.5 right-2 inline-flex items-center gap-1 rounded-full bg-[#bdf25d] px-2 py-0.5 font-mono text-[9px] font-semibold uppercase tracking-wider text-black">
        <Lucide.Pencil size=9 \"aria-hidden"="true" />
        {t`Edit`}
      </span>
      children
    </button>
  | UseEditable.Editing =>
    <div
      className={Util.cx([
        "rounded-lg border-2 border-[#94c93a] px-2.5 py-2.5 shadow-[0_0_0_4px_rgba(189,242,93,0.18)]",
        className,
      ])}>
      editor
      <div className="mt-2.5 flex items-center justify-end gap-1.5">
        <button
          type_="button"
          onClick={_ => onCancel()}
          className="inline-flex items-center gap-1.5 rounded-md border border-gray-200 bg-white px-3 py-1.5 text-xs font-semibold text-gray-600 transition-colors hover:bg-gray-50 focus:outline-none focus-visible:ring-2 focus-visible:ring-[#94c93a] dark:border-[#3a3b40] dark:bg-[#222326] dark:text-gray-300 dark:hover:bg-[#26272b]">
          <Lucide.X size=13 \"aria-hidden"="true" />
          {t`Cancel`}
        </button>
        <button
          type_="button"
          onClick={_ => onCommit()}
          className="inline-flex items-center gap-1.5 rounded-md bg-[#bdf25d] px-3 py-1.5 text-xs font-semibold text-black transition-colors hover:bg-[#aee050] focus:outline-none focus-visible:ring-2 focus-visible:ring-[#94c93a] focus-visible:ring-offset-1">
          <Lucide.Check size=13 \"aria-hidden"="true" />
          saveLabel
        </button>
      </div>
    </div>
  }
