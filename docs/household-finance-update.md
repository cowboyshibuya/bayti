# Household and finance update

Implemented November 1, 2026.

- Household switching uses the same portalled dropdown as the account menu, including an opaque surface, keyboard navigation, and focus restoration.
- Modal action footers have no Cancel button or button shadow. Closing a dirty form offers an in-app discard prompt; pending saves still block dismissal. Back actions retain the shared header control and form guards.
- The dashboard links an overdue bill banner directly to the Overdue tab. The family money heading no longer has a description.
- Bills and expenses use shared tables in their pages and Accounting, including monthly report detail. Projections also use tables. Lists have row-size controls, previous/next navigation, and optional calendar-date grouping; financial lists start grouped.
- Documents use server response pages with filtering and sorting applied before slicing. Pagination can reach records beyond the old 250-record screen limit. Counts and storage totals cover the filtered results, and grouping preferences survive page changes.
- Settings includes a Providers & issuers section with create, edit, delete, contact details, notes, suggested titles, and default expense categories. Profiles belong to the household, and only admins/adults can change them. Existing financial records retain their original details when a profile changes or is removed. Household deletion/reset also removes saved profiles.
- Expense, bill, document, task, event, shopping list/item, folder, and reminder inputs suggest existing household records. Indexed title/provider searches find older matches. Selecting an expense suggestion restores its merchant and category; dates, amounts, owners, and paid state remain independent. New merchants/providers/issuers can be saved as reusable profiles directly in forms.
- Category icons appear in expense rows/cards, the expense category picker, category breakdowns, and recent dashboard expenses.

## Verification

Passed:

- 19 automated tests, including profile permissions, household isolation, duplicate names, profile deletion/reset, older-record suggestions, pagination boundaries, and document paging past 300 records.
- Frontend and Convex TypeScript checks.
- ESLint: no errors; 11 existing warnings.
- Next.js and Cloudflare production builds.
- Browser checks against an isolated development household: overdue banner/link, expense creation and keyboard reuse, profile editing, sharing profiles with bill forms, document issuer creation/reuse, expense pagination/filter reset, document response pages/page sizes, grouping preference, opaque light/dark menus, keyboard focus restoration, in-app discard, and pending-save dismissal protection with offline/recovery.
- Browser layout checks at 320, 390, 768, and 1440 pixels.
- Temporary QA households and their records removed after verification.

The backend changes are applied to the configured development deployment. Production has not been deployed. Notes remains the existing placeholder page; there is no note editor to add suggestions to.
