/* Turns a hidden feature on for the signed-in viewer when the page is opened
   with ?feature=<name>, e.g. /settings/profile?feature=playByPointLink, then
   drops the parameter from the URL. The server keeps it on for them from then
   on. The mutation returns the viewer, whose `features` Relay writes onto
   their User record, so whatever the feature gates appears at once. */

module Mutation = %relay(`
  mutation EnableFeatureFromUrlMutation($input: EnableFeatureInput!) {
    enableFeature(input: $input) {
      viewer {
        id
        features
      }
      errors {
        message
      }
    }
  }
`)

let paramKey = "feature"

let featureOf = (name: string): option<RelaySchemaAssets_graphql.enum_Feature_input> =>
  switch name->String.trim->String.toLowerCase {
  | "playbypointlink" => Some(PlayByPointLink)
  | _ => None
  }

@react.component
let make = () => {
  let (params, setParams) = Router.useSearchParamsFuncWith()
  let (commit, _) = Mutation.use()
  let requested = params->Router.SearchParams.get(paramKey)

  React.useEffect1(() => {
    switch requested->Option.flatMap(featureOf) {
    | Some(feature) =>
      commit(
        ~variables={input: {feature: feature}},
        ~onCompleted=(_, _) =>
          setParams(prev => {
            prev->Router.SearchParams.delete(paramKey)
            prev
          }, {replace: true}),
      )->RescriptRelay.Disposable.ignore
    | None => ()
    }
    None
  }, [requested])

  React.null
}
