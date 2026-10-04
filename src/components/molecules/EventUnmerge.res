%%raw("import { t } from '@lingui/macro'")

/* Undoing a merge (the API's unmergeEvents): the merged event is deleted, its
   copies of everyone's places with it, and the events it was made from
   return as they were.
   Shared by the club events page's toast (ClubEventsMerge.Undo) and the
   merged event's own page (EventMergeNotes). */

module Mutation = %relay(`
  mutation EventUnmergeMutation($eventId: ID!) {
    unmergeEvents(eventId: $eventId) {
      events {
        id
      }
      errors {
        message
      }
    }
  }
`)

let errorCopy = (code: string) => {
  let ts = Lingui.UtilString.t
  switch code {
  | "MERGE_IN_USE" =>
    ts`This merged event has been used since — people joined or left, someone was charged, results were entered or its courts changed — so it can't be split back. Edit or cancel it instead.`
  | "TWIN_EXISTS" =>
    ts`An event just like one of the originals has been made since. Cancel it first, then undo the merge.`
  | "NOT_UNDOABLE" => ts`This event was merged before merges could be undone.`
  | "NOT_ALLOWED" => ts`Only its host and the club's full members can undo this merge.`
  | _ => ts`Something went wrong. Please try again.`
  }
}

/* Runs the mutation: the events brought back, or the error's copy. */
let use = () => {
  let (commit, undoing) = Mutation.use()
  let undo = (~eventId, ~onDone: array<string> => unit, ~onFailed: string => unit) =>
    commit(
      ~variables={eventId: eventId},
      ~onCompleted=(res, _) =>
        switch res.unmergeEvents.errors->Option.flatMap(errs => errs[0]) {
        | Some(e) => onFailed(errorCopy(e.message))
        | None => onDone(res.unmergeEvents.events->Array.map(e => e.id))
        },
      ~onError=_ => onFailed(errorCopy("")),
    )->RescriptRelay.Disposable.ignore
  (undo, undoing)
}
