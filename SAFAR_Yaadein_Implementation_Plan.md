# SAFAR Yaadein
## Personal trip albums for Flutter and FastAPI

**Release goal** — When a journey ends, each eligible traveller gets a private link to a photo book that follows the stops they remember. The gallery holds every permitted photo. The story presents a selection. The PDF includes only exportable material.

**Scope** — This design follows the team's project inventory. All new names, routes and defaults below are proposals. Confirm existing symbols in `app/` and `backend/` before coding. Leave the nested clone and empty scaffolding alone. Keep the root `.env` untracked. The first release handles images only.

## 1. The experience to build

1. **Join trip.** Show a short explanation of album visibility. Offer optional trip-only selfie matching when available. Skipping this step preserves manual tagging and access to shared scenes.
2. **Upload.** Use the existing multi-upload picker. A private batch review groups suggestions by audience, such as “Only Arjun”, “Arjun and Neha”, “Trip scenery” and “Check these”. Show the actual recipients and let the uploader edit or confirm a batch. Leave unresolved items private.
3. **End trip.** Queue a personal edition for every approved participant, including the host. An unfinished uploader review must not block other members. Late confirmations update the same edition.
4. **Open.** The existing in-app notification opens a recipient-specific link. After login, show the cover, then the trip as a sequence of stops. Offer Story, Gallery and Export. Keep My Uploads separate so the photographer can manage submissions.
5. **Correct.** A viewer can hide a photo for themselves or flag a wrong tag. A wrong-recipient report immediately suspends that photo's distribution pending uploader review. The uploader can revoke sharing or delete their contribution.

### Example acceptance fixture

Four members A, B, C and D finish a trip. D uploads the following images. All recipients below refer to personal albums, independent of D's management rights.

| ID | Content | Confirmed audience | Export allowed |
| --- | --- | --- | --- |
| 1 | A holding tea | A | Yes |
| 2 | A and B at the viewpoint | A, B | Yes |
| 3 | B and C on a bridge | B, C | No |
| 4 | Empty valley | A, B, C, D | Yes |
| 5 | Person facing away, unidentified | Pending | No |
| 6 | A portrait marked private | Nobody | No |
| 7 | Full group | A, B, C, D | Yes |

Expected galleries are A = [1, 2, 4, 7], B = [2, 3, 4, 7], C = [3, 4, 7], D = [4, 7]. B's PDF may include 2, 4 and 7 only. A story can use fewer photos than its gallery. D can manage all seven uploads.

## 2. Protect the existing media path first

- Inventory every place a photo appears, including list responses, trip covers, thumbnails, chat attachments if reused, original files, existing album endpoints, exports and notifications. Record current response shapes before changing them.
- Add a single FastAPI policy service with separate actions for managing an upload, viewing an album item and exporting it. Resolve the viewer from the verified JWT. Confirm all referenced IDs belong to the same trip. Never trust a viewer ID supplied by Flutter.
- Remove public static access to trip uploads. Store local files outside the web root. With Supabase, keep objects private and restrict direct reads. Have FastAPI authorize and stream the requested variant in both backends. Keep privileged storage credentials server-side. A copied storage URL must not bypass the API.
- Return stripped display images without embedded GPS or device metadata. Keep raw file access separate. Apply the same rules to thumbnails. Use private, no-store responses and clear account-scoped caches on logout. Never log selfies, bearer tokens or private media URLs.
- Release outside a trusted development setup only with a real JWT secret, disabled demo accounts, restricted origins, HTTPS, rate limits and protected credential storage. Disable existing seeded demo credentials on hosted databases. Do not send face data to a text-generation service.

### Policy contract

For personal albums, both membership and the photo's current recipient set must allow the requested action. No host override. Default to no access. Apply this rule before ranking, writing prompts, producing chapter counts or rendering covers.

```python
def allowed(viewer, photo, action):
    if photo.deleted or not current_member(viewer, photo.trip_id):
        return False
    if action == "manage":
        return viewer.id == photo.uploader_id
    if action not in {"view", "export"} or photo.state != "approved":
        return False
    if hidden_by(viewer, photo) or not active_grant(photo, viewer):
        return False
    return action == "view" or photo.export_allowed
```

Use one query equivalent to this policy for lists and batch work. Enforce the same decision on individual reads. Check ownership and current revision separately for editions and PDFs. The uploader has a distinct management path for their own files.

## 3. Schema and migration

Introduce versioned migrations, preferably Alembic if compatible with the current ORM. Back up and baseline the existing database, then test upgrades on a populated SQLite copy and a disposable Postgres database. Retire overlapping startup ALTER helpers. Extend existing entities where they already represent the same thing.

| Proposed storage | Fields and constraints |
| --- | --- |
| Existing trip | album_revision, lifecycle status. Increment the revision transactionally whenever relevant inputs change. |
| Existing photo | uploader_id, trip_id, private object key, state, category, export_allowed, analysis_version. Reuse EXIF, quality, blur and duplicate data. |
| photo_grants | Unique (photo_id, member_id), reason, confirmed_by, confirmed_at, revoked_at. Index by member and photo. |
| photo_preferences | Unique (member_id, photo_id), hidden flag and personal favourite. Never allow a preference to grant access. |
| album_editions | Unique (trip_id, member_id), active_revision, state, manifest_json, cover override and style choice. |
| album_links | Random opaque public ID, edition_id, recipient_id, expires_at, revoked_at. One current link per edition. This ID is a locator only. |
| album_jobs | Unique job key, task, scope, revision, status, attempts, available_at, lease_until, error_code. |
| Optional matching | trip_face_profiles with trip/member key, consent version, encrypted template, model version and expiry. Keep suggested matches separate from grants. |

**Migration default** — Preserve the originals. Mark legacy photos with unknown audiences as pending. Reissue access through uploader review. Quarantine records with missing ownership. Disable legacy shared PDFs, old public paths and old aggregate responses before rollout. Previously downloaded files cannot be recalled.

**Audience default** — Materialize explicit grants even for approved scenery, using eligible members at confirmation. Later joiners receive no automatic historical access. Leaving revokes grants and the link. Rejoining requires fresh grants. Keep an ended trip's approved members eligible while they retain access to its memories.

## 4. Processing and reliable generation

### On upload

Reuse the existing image validation, EXIF extraction and thumbnail generation. Save a private record and enqueue analysis in one transaction. Compute neutral properties once per photo and model version. Defer choosing the best duplicate until the viewer's access has been resolved. Never discard a user's only visible shot because a hidden one scored higher.

**First release** — Manual people tags and explicit scenery confirmation. Support applying the same audience to multiple images. Use existing scene labels to sort the review queue. Images of documents, tickets, screens, unidentified people or uncertain content stay pending.

**Optional matching release** — Run a person detector alongside face detection. Compare eligible faces locally against consenting members of that trip only, using a separately evaluated face embedding model. CLIP/LAION continues to support scene and aesthetic scoring. Require appropriate consent for processing the images. If unavailable, keep the batch manual. A silhouette, unknown face, partial match, ambiguous scores or failed model must never default to scenery.

Use a labelled, consented test set spanning lighting, group sizes, similar faces and occlusions. Measure wrong-person suggestions and missed matches. Tune the minimum score and lead over the second candidate on held-out data. Check model and weight licensing before use. Only uploader confirmation creates grants. Delete the source selfie after enrollment. Delete templates at withdrawal or the end of the disclosed matching window. For late uploads outside that window use manual review. Clear pending suggestions on withdrawal and let members remove previously confirmed tags.

### On journey completion

1. Commit the ended state, revision and generation work atomically. Use a durable database job table with a single separate worker on the local SQLite setup. Start it alongside FastAPI. Poll jobs, claim atomically, renew leases and reclaim expired leases after a crash. Use bounded retries and an explicit retry action after exhaustion.
2. Build one job per eligible member, keyed by trip, member and revision. A repeated End Trip request must leave the same work in place. On resume, invalidate the old edition and stop stale jobs from publishing. Rebuild when the journey ends again.
3. Query permitted photos for that member. Group by local capture day and actual stop, using confirmed place or time metadata. Use upload order as the final fallback. Do not claim the member visited a skipped stop based on a group landscape. Keep such photos in the gallery or a clearly labelled shared section.
4. Within each permitted set, group similar shots and rank candidates. Choose the cover and chapter photos, then generate text only from permitted inputs. Render a neutral “No shared photos yet” page for an empty set and retain its link.
5. Before publishing, verify membership, ended state and revision again. Save the manifest and enqueue a single notification transactionally. Existing notification polling is enough for the first release.
6. On late uploads or edits, queue a fresh revision. On revocation, block outdated manifests, text and PDFs immediately. Serve a live filtered gallery while rebuilding. Begin with trip-wide revision invalidation for simplicity. Optimise to affected members later.

A worker crash, missing GPU or model timeout should never cause a broader audience. With no CLIP use blur, resolution, time and manual favourites. With no language model use stop names, dates and short factual captions.

## 5. Make the album recognisably SAFAR

Carry the live journey's Polaroid trail into the finished book. A thin route line moves from stop to stop, with a date stamp at each chapter. End on a postcard that traces the shared route. Use a decorative line if the route is missing. Do not imply precise location history.

| Page | Selection and layout |
| --- | --- |
| Cover | One strong personal image or a shared landscape. Use the destination, verified dates and “Through [name]’s eyes”. Respect a permitted manual cover. |
| First stop | One wide scene plus an optional candid and a detail. Use a member's approved note in handwriting only when supplied. |
| Same moment, different eyes | Pair two permitted photos from different contributors at a nearby time and the same confirmed stop. Show a swipe comparison. Skip when evidence is weak. |
| Through their eyes | Prioritise confirmed images of the viewer taken by somebody else. Credit the photographer if permitted. |
| Together | Present a complete group frame with safe margins. Use a film strip for separate moments. |
| Postcard | Final favourite, the route and a closing line. Offer a separate export preview using exportable inputs only. |

**Starting design rules** — Choose a palette from visible photos and map it onto one of three ThreeUI presets. For Coorg use pine, cream and rust. For a beach use ocean, sand and coral. For a road trip use ink, paper and amber. Keep user-selected app chrome and accessible controls consistent. Let people change the book style separately.

Use one hero for a single photo, a diptych for two, a hero and details for three and a curated strip for larger sets. Protect faces from crops. Avoid consecutive identical layouts, empty chapters and repeated hero photos. A short trip can be a single postcard. Keep the layout deterministic for a given edition revision. Allow manual ordering to survive regeneration by retaining only still-eligible IDs.

**Proposed ranking heuristic** — Scale each term to 0–1. Start with 35% technical quality, 30% viewer relevance, 20% visual appeal and 15% novelty within the chapter. Redistribute missing weights. Reserve room for a setting and group shot when available. Use a stable ID tie-break. These weights are starting values to test with the team.

### One render contract

Store references, layout choices and copy in an edition manifest. Keep signed URLs, face vectors and hidden IDs out of it. Example for A in the fixture follows.

```json
{
  "version": 1,
  "revision": 8,
  "style": "pine_paper",
  "cover": {"photo_id": 1, "title": "Coorg"},
  "chapters": [
    {
      "title": "The viewpoint",
      "layout": "diptych",
      "photo_ids": [4, 2],
      "caption": "Day 2 · Morning"
    }
  ],
  "postcard": {"photo_id": 7}
}
```

FastAPI selects a layout from an allowlist and validates IDs. Flutter renders native widgets. The existing PDF renderer follows the same schema using a freshly filtered export set. Recompose captions and pages when view-only photos are omitted. Avoid generating an export if no images qualify. Keep full-resolution galleries paginated and independent of the curated story.

Build titles and captions from approved stop names, dates, scene labels and permitted notes. Default to local templates or Ollama. Require informed opt-in before sharing permitted text with a cloud model. Never pass raw photos, selfies, precise coordinates, private notes or the whole group's story by default. Validate structured text and fall back on any error. Never ask a language model to decide access.

## 6. Proposed API and Flutter integration

Adapt existing routes when possible. All album data endpoints require a signed-in user. Treat every trip, photo, export and job ID as untrusted.

| Operation | Contract |
| --- | --- |
| GET /trips/{trip}/photos/review | Only the caller's uploads and suggested recipients. Paginate by batch. |
| PUT /trips/{trip}/photos/{photo}/audience | Uploader replaces recipients, category and export permission. Check expected version and trip membership. Add a bulk variant for review. |
| GET /trips/{trip}/album/me | Return current state, revision and permitted manifest when ready. Never accept a target user. |
| GET /trips/{trip}/album/me/gallery | Return paginated permitted items with personal, group and place filters. |
| GET /photos/{photo}/media/{variant} | Authorize the variant before reading bytes. Provide a restricted uploader preview for pending items. |
| PATCH /trips/{trip}/album/me | Save style, cover and order after validating every ID. |
| POST /photos/{photo}/feedback | Hide, report a wrong tag or request review. |
| POST /trips/{trip}/album/me/link | Return current link or explicitly rotate it. DELETE revokes it. |
| GET /album-links/{opaque_id} | Resolve only for the bound recipient with active membership and a valid link. |
| POST /trips/{trip}/album/me/export | Queue PDF and return a job ID. GET /album-exports/{id} rechecks the viewer, revision and export rights. |
| PUT or DELETE /trips/{trip}/album/me/face-profile | Optional later enrollment and withdrawal. Never return templates. |

Use 401 for unauthenticated API requests, 404 for unavailable foreign resources, 409 for conflicting edits and 202 for queued work. Return a neutral landing page before login. No photograph, trip name or private metadata in a messaging app's link preview.

**Link flow** — Generate an opaque random locator automatically when creating an edition. Send a relative path such as `/a/{opaque_id}` through the existing in-app notification. After authentication, resolve it to the recipient's current edition. Forwarding it to another signed-in member must fail. Rotation disables the old locator. Revoking a locator does not revoke the recipient's ordinary in-app membership.

**Local versus hosted** — For the laptop demo use the configured server and in-app navigation on a reachable network. A link usable from outside the network needs a reachable HTTPS backend and web landing page. Configure Android App Links and iOS Universal Links for the chosen domain when deploying. Provide a Flutter web reader or authenticated web fallback before promising app-free viewing.

**Flutter work** — Add an album repository, Riverpod providers keyed by account and trip, and go_router paths for review, reader and link resolution. Preserve the pending path through sign-in. Build Story with a lazy scrolling list, Gallery with a paged grid and Export with a preview. Refresh on open, resume, notification and access errors. Clear stale image caches on account change and access loss. Support large text, reduced motion, retry and empty states.

## 7. Pull requests and acceptance criteria

| PR | Deliverable | Merge check |
| --- | --- | --- |
| 1 | Migration, protected storage, JWT checks and retirement of legacy bypasses | Anonymous media reads fail. Migration retains files and quarantines unconfirmed audiences. |
| 2 | Upload review, manual grants and per-member gallery | The four-account fixture passes on list, thumbnail and direct photo reads. |
| 3 | End-trip worker, revisions, links and notifications | Restart mid-job, retry End Trip and forward a link. Only one current edition and notification per intended event survive. |
| 4 | ThreeUI reader, three visual presets, safe captions and PDF | On a CPU-only laptop with no AI key, all four accounts get usable books. B's PDF excludes photo 3 and all copy derived from it. |
| 5 | Optional local matching and bulk confirmation | Skipping enrollment, uncertain matches, wrong tags and withdrawal all preserve manual operation. |
| 6 | Hosted links, deployment checks and pilot | A second device outside the development network opens its own edition after login. Old and cross-account links fail. |

**Recommended demo milestone** — Complete PRs 1–4. Demonstrate two different books from one trip, then withdraw a photo and verify the old thumbnail, story and server-hosted PDF are unavailable. The corrected book should appear at the same personal link.

### Regression checklist

- Run existing backend and Flutter tests plus the new authorization matrix on every change. Use fixtures with non-sensitive images. Verify SQLite and Postgres migration paths.
- Test a solo trip, no photos, a viewer with only scenery, a skipped stop, an interrupted trip, missing EXIF, late uploads, identical photos with different audiences and a revoked cover.
- Check that another viewer cannot learn private captions, counts, file names, embedded GPS, thumbnails, export IDs or content through legacy routes. Verify logout and login on one device.
- Remove a member while a worker is generating. Confirm it cannot publish stale content. Repeat with a revoked grant while an export is rendering.
- Compare Flutter screenshots at narrow and wide widths. Inspect PDF page breaks, long names, group portraits and one-photo chapters.
- Record worker time, peak memory, retries and pending review counts using a representative CPU-only trip. Keep personal media and names out of metrics. Set performance targets from the pilot.
- Roll out behind a feature flag. On rollback retain all authorization checks and disable album delivery. Never restore public uploads as a fallback.

### Engineering references

- [OWASP authorization guidance](https://cheatsheetseries.owasp.org/cheatsheets/Authorization_Cheat_Sheet.html)
- [Supabase private storage and access models](https://supabase.com/docs/guides/storage/buckets/fundamentals)
- [FastAPI background task considerations](https://fastapi.tiangolo.com/tutorial/background-tasks/#caveat)
