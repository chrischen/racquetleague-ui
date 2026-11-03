// Typography for the site's plain text pages (the Pickle Tails privacy
// policy, support and notices): headings, paragraphs and lists in the
// ClipSharePage's container, dark-mode aware (PkuruLayout toggles `dark`).
module Title = {
  @react.component
  let make = (~children) =>
    <h1 className="text-2xl font-semibold tracking-tight text-gray-900 dark:text-gray-100 sm:text-3xl">
      children
    </h1>
}
module H2 = {
  @react.component
  let make = (~children) =>
    <h2 className="mt-8 text-lg font-semibold text-gray-900 dark:text-gray-100"> children </h2>
}
module P = {
  @react.component
  let make = (~children) =>
    <p className="mt-3 leading-relaxed text-gray-700 dark:text-gray-300"> children </p>
}
module Ul = {
  @react.component
  let make = (~children) =>
    <ul className="mt-3 list-disc space-y-1.5 pl-5 leading-relaxed text-gray-700 dark:text-gray-300">
      children
    </ul>
}
module Ol = {
  @react.component
  let make = (~children) =>
    <ol className="mt-3 list-decimal space-y-1.5 pl-5 leading-relaxed text-gray-700 dark:text-gray-300">
      children
    </ol>
}
module Li = {
  @react.component
  let make = (~children) => <li> children </li>
}
// A link out of the site (an upstream repository, a licence text).
module A = {
  @react.component
  let make = (~href, ~children) =>
    <a
      href
      target="_blank"
      rel="noopener"
      className="underline decoration-gray-400 underline-offset-2 hover:text-gray-900 dark:hover:text-white">
      children
    </a>
}
// A link within the site, its language kept.
module Link = {
  @react.component
  let make = (~to, ~children) =>
    <LangProvider.Router.Link
      to
      className="underline decoration-gray-400 underline-offset-2 hover:text-gray-900 dark:hover:text-white">
      children
    </LangProvider.Router.Link>
}
