// Storybook support for ChatComposer.stories.tsx; the app never imports this.
// Holds the text the composer edits and records what it sends.
@genType @react.component
let make = (
  ~initial: string="",
  ~placeholder: string="Write a message",
  ~busy: bool=false,
  ~disabled: bool=false,
  ~onSend: string => unit=_ => (),
) => {
  let (value, setValue) = React.useState(() => initial)
  <div className="w-[28rem] max-w-full p-4">
    <ChatComposer
      id="story-composer"
      label="Write a message"
      value
      onChange={next => setValue(_ => next)}
      onSend={() => {
        onSend(value)
        setValue(_ => "")
      }}
      canSend={value->String.trim != "" && !busy && !disabled}
      placeholder
      sendLabel="Send"
      busy
      disabled
    />
  </div>
}
