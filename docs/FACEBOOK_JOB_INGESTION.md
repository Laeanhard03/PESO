# Facebook job-post intake

JobKonek now has a moderated Facebook intake adapter in the existing Flutter + Express + MongoDB application.

## What is implemented

- IT Admin can submit a public Facebook Page post permalink and copied source text from the Admin → Jobs → Facebook Jobs tab.
- The backend validates the HTTPS Facebook host, normalizes tracking parameters, and deduplicates by Page ID + post ID when provided, otherwise by normalized permalink.
- Queue records retain the source Page name/ID, post ID, permalink, post date, original text, intake method, review status, and reviewer decision.
- When an authorized Page ID and Page access token are configured on the server, IT Admin can request an on-demand Meta Page Feed sync. Each request fetches up to three batches of 100 Page posts; the saved cursor is resumed by the next manual sync.
- Imported posts go to the private facebookJobPosts moderation queue. They are not public vacancies.
- IT Admin must complete and verify the employer, job title, location, salary, employment type, description, requirements, vacancy count, and category. Local Recruitment Activity also requires its Philippine recruitment dates.
- An explicit publish action creates the vacancy in the existing jobPostings collection through the shared createJobPostingRecord validator. The source provenance is retained on the job record. A unique source fingerprint prevents publishing the same Facebook post twice.
- Rejecting a post preserves the source evidence and reviewer metadata. It does not delete the record.
- IT Admin can attach or replace one JPG, PNG or WEBP job-poster image per review record (maximum 5 MB). The original image is stored privately in the existing profileArtifacts GridFS bucket with a Facebook-post ownership tag; the preview route is Admin-only and sends private, no-store headers.
- Poster OCR reuses the existing extractResumeImageTexts Tesseract/canvas pipeline and its image downscaling, pixel limits, and confidence checks. The queue stores the OCR status, confidence, transcription, and timestamp. IT Admin can preview the original and retry OCR.
- The publication dialog includes poster transcription as explicitly unverified evidence. It does not fill verified employer/job fields automatically, and OCR text is not exposed by the public job-feed serializer.

## Server configuration

Optional backend environment variables:

- FACEBOOK_PAGE_ID
- FACEBOOK_PAGE_NAME
- FACEBOOK_PAGE_ACCESS_TOKEN
- FACEBOOK_GRAPH_API_VERSION (defaults to v27.0)

The access token is read only by the Node backend and is sent to Graph API in the Authorization bearer header. It is never returned from status/queue APIs or shipped to Flutter. Do not put it in a client build, commit it, or write it to logs.

Manual permalink/text intake remains available when the Meta connector is not configured.

## Meta access boundary

Use the official Page Feed API for a Page the PESO office is authorized to manage. Meta permissions and Page task access must be granted to the person/app that connects the Page. For a Page PESO does not manage, Page Public Content Access (PPCA) and Meta App Review may be necessary; approval is not guaranteed. Do not use unofficial logged-in-page scraping or store personal Facebook credentials.

The API sync is deliberately on-demand. No automatic polling timer or background scheduler is created by this feature, and no Facebook post is automatically published. This avoids depending on long-lived in-process timers in serverless hosting.

## Current limitations

- The manual fallback requires the admin to paste the source text and permalink.
- The current Page Feed adapter queues text/story fields and source permalinks. Poster-image OCR is supported for one attached JPG/PNG/WEBP image per post; video/Reels parsing and AI field extraction are not implemented.
- Admin must transcribe/verify the job fields in the publication dialog. Poster OCR can misread names, amounts, dates and requirements; compare it with the original image and do not infer missing or unclear details.
- Meta credentials, permissions, Page assignment and App Review are deployment configuration tasks. A configured token has not been authenticated against a live PESO Page as part of local implementation tests.

## Storage boundary

facebookJobPosts stores the review queue and facebookJobIngestionState stores the Page Feed cursor. Approved vacancies remain in the existing jobPostings collection and feed services. The Go Mini-AI remains downstream for job discovery/matching and is not used as the Facebook source connector.
