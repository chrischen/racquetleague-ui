%%raw("import { t } from '@lingui/macro'")

/* Who sees the viewer among the players organizers are suggested to invite
   (the server's InviteRecommendations): anyone, the default, or nobody. It
   only hides them from suggestions; organizers can still invite them
   directly, and aren't told. A choice is saved as soon as it's picked; the
   mutation returns the viewer, which Relay writes onto this User record. */

module Fragment = %relay(`
  fragment InviteSuggestionsCard_user on User {
    id
    suggestForInvites
  }
`)

module Mutation = %relay(`
  mutation InviteSuggestionsCardMutation($enabled: Boolean!) {
    setSuggestForInvites(input: { enabled: $enabled }) {
      viewer {
        id
        suggestForInvites
      }
      errors {
        message
      }
    }
  }
`)

let optionClass = (~selected) =>
  "px-4 py-2 text-sm font-medium transition-colors focus:outline-none focus-visible:ring-2 focus-visible:ring-[#a3e635] disabled:cursor-wait " ++ (
    selected
      ? "bg-[#a3e635] text-gray-900"
      : "bg-white text-gray-700 hover:bg-gray-50 dark:bg-[#1a1a1a] dark:text-gray-300 dark:hover:bg-gray-800"
  )

@react.component
let make = (~user) => {
  open Lingui.Util
  let data = Fragment.use(user)
  let (commit, saving) = Mutation.use()
  // The choice being saved, shown at once.
  let (pending, setPending) = React.useState(() => None)
  let (failed, setFailed) = React.useState(() => false)
  let enabled = pending->Option.getOr(data.suggestForInvites->Option.getOr(true))

  let choose = value =>
    if value != enabled && !saving {
      setFailed(_ => false)
      setPending(_ => Some(value))
      commit(
        ~variables={enabled: value},
        ~onCompleted=(res, _) => {
          setPending(_ => None)
          if res.setSuggestForInvites.errors->Option.getOr([])->Array.length > 0 {
            setFailed(_ => true)
          }
        },
        ~onError=_ => {
          setPending(_ => None)
          setFailed(_ => true)
        },
      )->RescriptRelay.Disposable.ignore
    }

  let option = (~value, ~label) =>
    <button
      type_="button"
      role="radio"
      ariaChecked={enabled == value ? #"true" : #"false"}
      disabled=saving
      onClick={_ => choose(value)}
      className={optionClass(~selected=enabled == value)}>
      label
    </button>

  <WaitForMessages>
    {() =>
      <div
        className="mt-8 border border-gray-200 dark:border-gray-800 rounded-lg overflow-hidden bg-white dark:bg-[#1a1a1a] transition-colors">
        <div className="px-4 py-5 sm:px-6">
          <h3
            className="text-sm font-semibold uppercase tracking-wider text-gray-500 dark:text-gray-400">
            {t`Invite suggestions`}
          </h3>
        </div>
        <div className="px-4 pb-6 space-y-4">
          <p className="text-sm text-gray-600 dark:text-gray-400">
            {t`When organizers invite people to their events, we suggest players who'd fit. Choose who can see you in those suggestions. Either way, organizers can still invite you directly.`}
          </p>
          <div className="space-y-2">
            <p
              id="invite-suggestions-label"
              className="text-sm font-medium text-gray-900 dark:text-gray-100">
              {t`Who can see you in invite suggestions`}
            </p>
            <div
              role="radiogroup"
              ariaLabelledby="invite-suggestions-label"
              className="inline-flex divide-x divide-gray-200 dark:divide-gray-700 overflow-hidden rounded-lg border border-gray-200 dark:border-gray-700">
              {option(~value=true, ~label=t`Anyone`)}
              {option(~value=false, ~label=t`Nobody`)}
            </div>
          </div>
          {failed
            ? <p className="text-sm text-red-600 dark:text-red-400" role="alert">
                {t`Couldn't save your choice. Please try again.`}
              </p>
            : React.null}
        </div>
      </div>}
  </WaitForMessages>
}
