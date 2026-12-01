# ADR-920: Delete, duplicate and change the type of a subscription package
Date: 2026-12-01
Status: Accepted
Amends: ADR-096 (a sold package kept its type), ADR-660, ADR-770

## Context
Staff could only retire a package («Απόσυρση», ADR-660). A package created by
mistake stayed in the list for ever, a package that needed only a few
changes had to be typed again from scratch, and a package made as the wrong
type (for example «Πρόσθετο» instead of «Συνδρομή») could only be fixed by
duplicating it, because the API refused a type change once anyone had held
it (`package_type_change_requires_copy`).

ANR (2026-12-01) asked for all three, with a decluttered screen and small
changes to the existing ones. The mockup
(`package-delete-copy-type-mockups-2026-12-01.html`) was approved with the
recommended options (2A, 3A, 4A, picks α–ζ, section 5α–δ) and the decisions
in its comments.

## Decision

### One ✎ for edit, duplicate and delete
The package's side panel keeps its top row of chips: «● Διαθέσιμο» (green
while it sells) and the audience chip (an eye and «Όλοι» / «Όσοι το έχουν» /
«Κρυφό»), now compact pill buttons instead of blocks with a subtitle and a
switch. Next to them, a thin ✎ (1.7 stroke) in a dark 36px circle with a soft
shadow (`MoreMenu` variant `lux`) opens: «Επεξεργασία πακέτου», «Αντιγραφή ως
νέο πακέτο», a separator and the red «Διαγραφή πακέτου…». The old footer
buttons are gone. Only staff with «Πακέτα» (`manage_packages`) see the ✎.

### Delete (2A, α, β, γ)
* `GET /admin/finance/packages/:id/usage` says what keeps a package:
  members who hold it now (the first 8 named, with photos), members who
  held it before, invoices (by header or line), desk payment requests,
  company contracts and seasons.
* «Ιστορικό» (α) is any of those. A package with none is deleted for good
  by `DELETE /admin/finance/packages/:id` after one confirmation whose red
  button names the package (β, no typing). Other packages stop naming it
  in their compatible, prerequisite and conversion settings (γ,
  `PackageContract.forget_package/2`). Perk eligibility versions are
  immutable and keep the id, which then matches nobody.
* Otherwise the API answers 409 `package_in_use` with the usage, and the
  dialog explains who and how much and offers to retire it instead:
  «Απόσυρση και μεταφορά…» (the ADR-660 dialog with a replacement) when
  someone holds it now, plain «Απόσυρση» when only history remains.
* Recorded in the activity log as `package.delete` with the name.

### Duplicate (3A, δ)
«Αντιγραφή ως νέο πακέτο» opens the creation wizard filled with every
setting of the original and the name «… (αντίγραφο)»; staff change what they
want and save. `POST /admin/finance/packages/:id/copy` creates an unrelated
package with a new id and a code from its name (δ), and carries the settings
the form does not show (online sale, tax category, audience). Recorded as
`package.duplicate` with «Original → Copy». A source that is gone answers
404 `package_copy_source_not_found`.

### Change of type (4A, ε)
* In «Επεξεργασία» the type strip has «Αλλαγή», which shows the types as
  chips. Picking one keeps every value staff set except where the new type
  suggests something different from the old type; there the new type's
  suggestion is taken (ε), then its locks apply. A line says how many
  settings changed.
* The API no longer refuses the change. A purchase keeps the type it was
  bought as (ADR-770 snapshot). On save, the existing «Ισχύει και για όσους
  το έχουν;» sheet opens whenever the type changed and someone holds it.
  With «Μόνο για νέες αγορές» nobody's subscription changes.
  With «Και για όσους το έχουν τώρα», per holder (`PackageTypeChange.outcome/4`):
  * `switch` (subscription ↔ add-on): moves to the package as it is then
    from the start of their next period (an add-on's next period is its
    base's), through a pending `SubscriptionTermUpdate` with
    `%{"package_type" => to}`. On the day the snapshot, price, billing
    period and base are taken from the package; if the type changed again,
    the base is gone or renewal stopped, the move is superseded.
  * `needs_base`: would become an add-on with no subscription under it.
    They are left as they are and named in the sheet, with «Μεταφορά σε…»
    for one or all (the ADR-660 removal dialog with a replacement, one
    after the other).
  * `keeps`: one-off packages, shared or company packages, or nothing
    renews: they keep what they bought until it ends.
* Recorded under `package.update` with a `package_type` before/after.

### Retired packages are as if they did not exist (5α–δ)
Retired packages are hidden wherever active ones are offered: assigning a
package, the public page and online sale (already), «συνδυάζεται με»,
prerequisites and conversion (already), seasons, perks, referrals, member
benefits and company contracts. They keep their own section in the package
list. The analytics package filter and the revenue-per-package chart show
them only behind «Δείξε και τα αποσυρμένα», off by default. Old invoices and
member history keep the package name.

## Consequences
* No migration. `package_type_change_requires_copy` is no longer returned;
  its message stays for old clients.
* Deleting is irreversible by design and allowed only with no history, so
  no ledger, invoice or report ever points at a missing package.
