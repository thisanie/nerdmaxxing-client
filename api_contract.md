# NerdMaxxing API Contract

## Overview

- **Base path:** `/api/v1`
- **Format:** JSON request and response bodies
- **Authentication:** Send an access token on protected endpoints:

  ```http
  Authorization: Bearer <access_token>
  ```

- **Timestamps:** ISO 8601 datetime strings in UTC.
- **IDs:** Strings.
- **File uploads:** Uploaded files are stored in the configured S3-compatible blob storage.
- **Validation failures:** FastAPI returns `422 Unprocessable Entity` with a `detail` array.
- **Rate limiting:** Google authentication, token refresh, and username availability are rate limited per client IP.

## Common Responses

Successful protected calls may return `401 Unauthorized` when the bearer token is missing, invalid, expired, or belongs to a revoked session.

Application errors use this shape:

```json
{
  "detail": "Human-readable explanation."
}
```

### Blob storage configuration

Uploads require these environment variables:

```text
AWS_ENDPOINT_URL_S3=https://your-branch.storage.c-2.us-east-2.aws.neon.tech
NEON_STORAGE_BUCKET=your-bucket
AWS_ACCESS_KEY_ID=your-neon-token-id
AWS_SECRET_ACCESS_KEY=your-neon-s3-secret
AWS_REGION=us-east-2
S3_PUBLIC_URL=https://your-public-bucket-url
```

Create the bucket in Neon with `public_read` access if API responses should contain directly readable object URLs; set `S3_PUBLIC_URL` to the bucket's public base URL. Uploads are limited to 10 MB and support JPEG, PNG, WebP, PDF, and plain text.

## Health

### `GET /`

Returns service availability.

```json
{
  "status": "ok"
}
```

## Authentication

### `POST /api/v1/auth/google`

Exchanges a Google ID token for an application access and refresh token. Rate limited to 10 requests per minute.

Request:

```json
{
  "id_token": "google-id-token"
}
```

Response `200 OK`:

```json
{
  "access_token": "jwt",
  "refresh_token": "opaque-refresh-token",
  "token_type": "bearer",
  "user_id": "user-id",
  "username": null,
  "needs_username": true,
  "is_new_user": true,
  "display_name": "Ada Lovelace",
  "avatar_url": "https://example.com/avatar.png"
}
```

Returns `401 Unauthorized` for an invalid Google token or an unverified Google email address.

### `POST /api/v1/auth/refresh`

Rotates a refresh token and returns a new token pair. Rate limited to 30 requests per minute.

Request:

```json
{
  "refresh_token": "opaque-refresh-token"
}
```

Response `200 OK`:

```json
{
  "access_token": "jwt",
  "refresh_token": "new-opaque-refresh-token",
  "token_type": "bearer"
}
```

Returns `401 Unauthorized` when the refresh token is invalid, expired, or revoked.

### `POST /api/v1/auth/logout`

Revokes the supplied refresh token.

Request:

```json
{
  "refresh_token": "opaque-refresh-token"
}
```

Response: `204 No Content`.

## Users

### `GET /api/v1/users/username-availability?username={username}`

Checks availability for a username. Rate limited to 60 requests per minute. Usernames must be 3-24 characters and contain only letters, numbers, or underscores.

Response `200 OK`:

```json
{
  "username": "ada_lovelace",
  "available": true
}
```

Returns `422 Unprocessable Entity` for an invalid username.

### `GET /api/v1/users/{username}`

Public profile view. The `completed_challenges` collection contains only challenges that are both `PUBLIC` and `PUBLISHED`, and that the user has completed. Private, draft, active, and incomplete challenges are excluded. The completed challenge count uses the same filter.

### `GET /api/v1/users/{user_id}/follow-status`

Requires authentication. Returns whether the authenticated user follows the specified user.

Response `200 OK`:

```json
{
  "is_following": true
}
```

### `POST /api/v1/users/{user_id}/follow`

Requires authentication. Makes the authenticated user follow the specified user.
The followed user receives a `FOLLOW` notification containing the follower's
`actor_id`; active push tokens receive the same event when Firebase is configured.

Repeated follows are idempotent.

### `POST /api/v1/users/me/username`

Requires authentication. Sets the current user's first username.

Request:

```json
{
  "username": "ada_lovelace"
}
```

Response `201 Created`:

```json
{
  "username": "ada_lovelace"
}
```

Returns `409 Conflict` when a username already exists for the caller or is unavailable.

### `PATCH /api/v1/users/me/username`

Requires authentication. Updates the current user's username. The request, response, and validation rules are the same as `POST /api/v1/users/me/username`.

Returns `409 Conflict` when the requested username is unavailable.

### `PATCH /api/v1/users/me/profile`

Requires authentication. Accepts `multipart/form-data` with optional `name`, `bio`, and `avatar` fields. The `avatar` field must be an image file and replaces the current profile avatar in blob storage.

### `GET /api/v1/users/me/followers?search={search}&limit={limit}&offset={offset}`

Requires authentication. Lists the authenticated user's followers for selecting challenge invitees. `search` matches usernames and display names case-insensitively. `limit` defaults to `20` and must be 1-100.

### `GET /api/v1/users/me/invitations`

Requires authentication. Lists pending challenge invitations addressed to the authenticated user, newest first.

### `POST /api/v1/users/me/push-tokens`

Requires authentication. Registers or reactivates an FCM device token for the authenticated user. The client should call this after sign-in and whenever Firebase refreshes the token.

Request:

```json
{
  "token": "fcm-registration-token",
  "platform": "android"
}
```

`platform` must be `ios`, `android`, or `web`. The token is associated with the authenticated user; clients must not send a user ID.

### `DELETE /api/v1/users/me/push-tokens/{token}`

Requires authentication. Removes the authenticated user's registered FCM token. Call this when signing out if the device should stop receiving that user's pushes.

## Groups

### `POST /api/v1/groups`

Requires authentication. Creates a group and makes the creator its first active member.

Request:

```json
{
  "name": "Distributed Systems Study",
  "description": "A focused study group.",
  "visibility": "PRIVATE"
}
```

`visibility` is `PUBLIC` or `PRIVATE` and defaults to `PUBLIC`.

### `GET /api/v1/groups`

Requires authentication. Lists public groups. Supports `limit` (1-100, default 20) and `offset` (default 0). Each group includes the caller's `membership_status` when applicable.
Group responses include `id`, `name`, `description`, `visibility`, `creator_id`,
`member_count`, `membership_status` when applicable, and `created_at`.

### `GET /api/v1/groups/me`

Requires authentication. Lists every group where the authenticated user has active membership. This is also the group collection included in authenticated and public user profile responses as `groups`.

### `GET /api/v1/groups/{group_id}`

Requires authentication. Returns a group, including `creator_id`, and its active member count.

### `GET /api/v1/groups/{group_id}/members`

Requires authentication. Returns the group's members with user IDs, display names,
usernames, and membership status. Active members have status `ACTIVE`.

### `POST /api/v1/groups/{group_id}/join`

Requires authentication. Joins a public group immediately and returns an `ACTIVE` membership. For a private group, creates a `PENDING` request for the creator's approval. Repeated requests return `409 Conflict`.

### `DELETE /api/v1/groups/{group_id}/leave`

Requires authentication. Removes the caller's active membership or pending request.
For a creator with other active members, the request must include one other active
member as the new creator:

```json
{
  "new_creator_id": "active-member-user-id"
}
```

Ownership transfer and the creator's departure happen atomically. If the creator is
the only active member, leaving permanently deletes the group and its associated
data. Non-creators leave with no request body.

### `DELETE /api/v1/groups/{group_id}`

Requires authentication by the group creator. Permanently deletes the group and
its memberships, messages, challenge invitations, and group notifications. Other
users receive `403 Forbidden`.

### `GET /api/v1/groups/{group_id}/join-requests`

Requires authentication by the group creator. Lists pending requests with the requester's user information.

### `POST /api/v1/groups/{group_id}/join-requests/{user_id}/approve`

Requires authentication by the group creator. Converts the pending request to an active membership.

### `DELETE /api/v1/groups/{group_id}/join-requests/{user_id}`

Requires authentication by the group creator. Rejects and removes the pending request.

## Challenges

### `GET /api/v1/challenges?limit={limit}&offset={offset}`

Lists public, published challenges, newest first. `limit` defaults to `20` and must be 1-100. `offset` defaults to `0` and must be non-negative.

Response `200 OK`: an array of [Challenge](#challenge-object) objects.

### `GET /api/v1/challenges/private?limit={limit}&offset={offset}`

Requires authentication. Lists the authenticated user's private challenges, newest first. `limit` defaults to `20` and must be 1-100. `offset` defaults to `0` and must be non-negative.

Response `200 OK`: an array of [Challenge](#challenge-object) objects with `status` and `visibility` set to `PRIVATE`.

### `GET /api/v1/challenges/{slug}`

Gets one public, published challenge by slug.

Response `200 OK`: a [Challenge](#challenge-object) object.

Returns `404 Not Found` when no public, published challenge matches the slug.

### `GET /api/v1/challenges/{slug}/detail`

Requires authentication when the caller wants personal progress data. Returns the
complete read model used by the challenge journey screen. Public challenge
metadata and aggregate participant data may be returned for anonymous callers;
`progress` is empty when the caller has no participation.

Response `200 OK`:

```json
{
  "challenge": {
    "id": "challenge-id",
    "title": "Build a personal knowledge system",
    "image_url": "https://example.com/knowledge-system.png",
    "resources": [],
    "slug": "build-a-personal-knowledge-system-a1b2c3d4",
    "short_description": "Create a system for capturing and finding useful knowledge.",
    "full_description": "Define the workflow, choose tools, and create an initial set of notes.",
    "creator_id": "user-id",
    "difficulty_level": "BEGINNER",
    "aura_points": 20,
    "status": "PUBLISHED",
    "visibility": "PUBLIC",
    "estimated_effort_min_minutes": 60,
    "estimated_effort_max_minutes": 180,
    "estimated_duration_minutes": null,
    "verification_type": "SELF_REPORTED",
    "created_at": "2026-09-05T12:00:00Z",
    "updated_at": "2026-09-05T12:00:00Z",
    "published_at": "2026-09-05T12:00:00Z"
  },
  "stats": {
    "participant_count": 47,
    "completed_participant_count": 12
  },
  "progress": {
    "current_value": 42,
    "target_value": 60,
    "unit": "WPM",
    "baseline_value": 30,
    "best_value": 46,
    "average_value": 41,
    "accuracy_percent": 94,
    "attempt_count": 17,
    "logged_minutes": 120
  },
  "milestones": [
    {
      "id": "milestone-id",
      "order_index": 1,
      "title": "Reach 45 WPM",
      "description": "Build a steady pace above 92% accuracy.",
      "status": "CURRENT",
      "current_value": 42,
      "target_value": 45
    }
  ],
  "attempts": [
    {
      "id": "attempt-id",
      "value": 42,
      "unit": "WPM",
      "accuracy_percent": 94,
      "created_at": "2026-09-05T12:00:00Z"
    }
  ],
  "participants": [
    {
      "user_id": "user-id",
      "username": "pablo",
      "display_name": "Pablo",
      "avatar_url": null,
      "status": "IN_PROGRESS",
      "completed_at": null
    }
  ],
  "verification": {
    "type": "SELF_REPORTED",
    "target_value": 60,
    "target_unit": "WPM",
    "min_accuracy_percent": 95,
    "required_runs": 1,
    "instructions": "Complete one timed run with no paste or autocorrect."
  }
}
```

Rules:

- `challenge` uses the same shape as the [Challenge object](#challenge-object).
- `progress` contains the authenticated user's values when they participate;
  otherwise return zero values and the challenge's target metric.
- `milestones` must be ordered by `order_index`. Valid `status` values are
  `LOCKED`, `CURRENT`, and `COMPLETED`.
- `attempts` must be newest first and may be limited to the latest 20 records.
- `participants` may be limited to five preview users. The aggregate counts in
  `stats` must always represent the complete challenge population.
- `verification` must describe the requirements enforced by the evidence API.

### `POST /api/v1/challenges`

Requires authentication. Creates a private challenge owned by the caller. Accepts `multipart/form-data` with a `payload` field containing the challenge JSON, an optional `image` file, and one `resource_files` file for each resource in `payload.resources`, in the same order.

Request:

```json
{
  "title": "Build a personal knowledge system",
  "image_url": null,
  "resources": [
    {
      "title": "Getting Started",
      "url": null,
      "resource_type": "LINK",
      "rationale": "Provides the foundation for the challenge."
    }
  ],
  "short_description": "Create a system for capturing and finding useful knowledge.",
  "full_description": "Define the workflow, choose tools, and create an initial set of notes.",
  "difficulty_level": "BEGINNER",
  "estimated_effort_min_minutes": 60,
  "estimated_effort_max_minutes": 180,
  "verification_type": "SELF_REPORTED"
}
```

Response `201 Created`: a [Challenge](#challenge-object) object with `status` and `visibility` set to `PRIVATE`.

Rules:

- `title`: 3-160 characters.
- `image`: optional JPEG, PNG, or WebP file; the default image is used when omitted.
- `resources`: 1-20 resources.
- Each resource requires a corresponding uploaded `resource_files` file.
- `short_description`: 1-300 characters.
- `full_description`: at least 1 character.
- Each resource `title` is 1-160 characters and `rationale` is 1-1000 characters.
- `estimated_effort_min_minutes` and `estimated_effort_max_minutes`, when provided, must be at least 1; minimum cannot exceed maximum.
- `aura_points` is calculated by the backend from difficulty and estimated effort; challenge creators do not provide it.

## Challenge Invitations

### `POST /api/v1/challenges/{slug}/invitations`

Requires authentication and an existing participation in the challenge. Invites one of the caller's followers.

Request:

```json
{
  "invitee_id": "user-id"
}
```

Response `201 Created`: a pending invitation. The invitee receives an in-app notification whose body identifies the challenger and challenge.

Returns `403 Forbidden` when the target does not follow the caller, or when the caller has not joined the challenge. Returns `409 Conflict` when the invitation was already accepted or the target already participates.

### `POST /api/v1/invitations/{invitation_id}/accept`

Requires authentication by the invited user. Accepts the invitation and creates an accepted participation. The normal five-active-challenge limit applies.

Response `200 OK`: a [Participation](#participation-object) object.

### `POST /api/v1/invitations/{invitation_id}/decline`

Requires authentication by the invited user. Marks the pending invitation as `DECLINED` and returns the invitation.

### `POST /api/v1/challenges/{slug}/invite-link`

Requires authentication and an existing participation in the challenge. Creates a random, expiring link valid for 30 days. The token is stored hashed and the returned URL can be shared through any messaging app.

Response `200 OK`:

```json
{
  "url": "https://app.example.com/challenge-invites/token",
  "inviter_id": "user-id",
  "inviter_username": "ada_lovelace",
  "challenge_id": "challenge-id",
  "expires_at": "2026-10-05T12:00:00Z"
}
```

The URL base is configured with `APP_BASE_URL` and defaults to `http://localhost:3000`.

### `GET /api/v1/invitations/links/{token}`

Public endpoint. Returns the challenge title, inviter, and link status so a client can render a preview before sign-in.

### `POST /api/v1/invitations/links/{token}/accept`

Requires authentication. Accepts a valid share link and creates an accepted participation. Share links are available to any user except the inviter and are subject to the five-active-challenge limit.

### `GET /api/v1/users/me/notifications?unread_only={boolean}&limit={limit}&offset={offset}`

Requires authentication. Lists the authenticated user's in-app notifications, newest first. Set `unread_only=true` to filter to unread notifications. Challenge invitation notifications include the current `invitation_status`, so the status remains accurate after accepting or declining.

Notification response example:

```json
{
  "id": "notification-id",
  "notification_type": "CHALLENGE_INVITATION",
  "title": "New challenge invitation",
  "body": "ada_lovelace challenged you to Build a habit.",
  "invitation_id": "invitation-id",
  "invitation_status": "ACCEPTED",
  "is_read": true,
  "created_at": "2026-09-13T12:00:00Z"
}
```

Follow notifications must include the follower identity used for profile
navigation. Either provide `actor_username` directly or provide an `actor`
object containing `username`:

```json
{
  "notification_type": "FOLLOW",
  "actor_id": "user-id",
  "actor_username": "ada_lovelace",
  "body": "ada_lovelace started following you."
}
```

Reply and comment notifications must include the challenge and discussion
target. `discussion_id` identifies the parent comment and `reply_id`
identifies the reply to open:

```json
{
  "notification_type": "COMMENT_REPLY",
  "actor_id": "user-id",
  "actor_username": "ada_lovelace",
  "challenge_id": "challenge-id",
  "challenge_slug": "build-a-habit",
  "discussion_id": "comment-id",
  "reply_id": "reply-id",
  "body": "ada_lovelace replied to your comment."
}
```

### `PATCH /api/v1/notifications/{notification_id}/read`

Requires authentication. Marks an owned notification as read.

## Participation

### `GET /api/v1/participation/me`

Requires authentication. Lists all of the current user's challenge participations, most recently active first.

Response `200 OK`: an array of [Participation](#participation-object) objects.

### `POST /api/v1/participation/challenges/{slug}/accept`

Requires authentication. Accepts a public, published challenge.

Response `201 Created`: a [Participation](#participation-object) object.

Returns `404 Not Found` for an unknown or non-public challenge. Returns `409 Conflict` when already accepted or when the caller already has five `ACCEPTED` or `IN_PROGRESS` participations.

### `PATCH /api/v1/participation/{participant_id}`

Requires authentication. Changes the caller's participation state.

Request:

```json
{
  "status": "IN_PROGRESS"
}
```

Response `200 OK`: a [Participation](#participation-object) object.

Permitted transitions:

| Current status | Allowed target statuses |
| --- | --- |
| `ACCEPTED` | `IN_PROGRESS`, `PAUSED`, `REMOVED` |
| `IN_PROGRESS` | `PAUSED`, `REMOVED` |
| `PAUSED` | `IN_PROGRESS`, `REMOVED` |

Returns `404 Not Found` for a participation not owned by the caller and `409 Conflict` for an invalid transition.

### `POST /api/v1/participation/{participant_id}/progress`

Requires authentication. Logs time and an optional note for a participation in `IN_PROGRESS` or `SUBMITTED` status. The client promotes `ACCEPTED` or `PAUSED` participations to `IN_PROGRESS` before logging. A submitted participation remains pending verification; logging activity must not change its participation or verification status. `hours_spent` must be greater than 0 and no more than 24.

```json
{
  "hours_spent": 1.5,
  "note": "Built the first prototype."
}
```

Response `201 Created`: a progress log object. Logging progress updates the participation activity timestamp and the user's streak. A streak resets to `0` after more than 24 hours without a progress log.

Resource completion and metric-attempt endpoints must accept `IN_PROGRESS` or `SUBMITTED` participations. The client promotes `ACCEPTED` or `PAUSED` participations to `IN_PROGRESS` before these writes. Writes for `SUBMITTED` participations must preserve their participation and verification statuses.

### `GET /api/v1/participation/{participant_id}/progress`

Requires authentication. Lists progress logs for a participation owned by the caller, newest first.

### Resource completion state

The resource completion endpoint records the caller's completion state:

`POST /api/v1/participation/{participant_id}/milestones/{milestone_id}/resources/{resource_id}/complete`

The authenticated `GET /api/v1/challenges/{slug}/detail` response must return the caller's
completion state when the caller has an active participation. Each milestone resource should
include `completed` and `completed_at` fields, and each milestone should include its persisted
status and progress values. The response should also expose challenge-level progress so the client
can render progress after an app restart without relying on local UI state.

The public challenge definition must remain unchanged for unauthenticated callers; completion
fields are per-user state and must not be stored on the shared challenge resource catalog.

### `GET /api/v1/users/me/stats`

Requires authentication. Returns the current user's activity summary. The optional IANA `timezone` query parameter determines the local dates in `activity_days` and defaults to `UTC`.

Response includes `active_challenge_count`, `completed_challenge_count`, `day_streak`, `aura_points`, and `activity_days` for the latest seven local dates. Each activity day contains a `date` (`YYYY-MM-DD`) and an `active` boolean. Rank fields are also returned when available.

Example response:

```json
{
  "active_challenge_count": 0,
  "completed_challenge_count": 0,
  "day_streak": 0,
  "aura_points": 0,
  "activity_days": [
    { "date": "2026-11-10", "active": true }
  ],
  "rank": "E",
  "rank_progress": 0,
  "next_rank": "D",
  "aura_to_next_rank": 0
}
```

## Provider Diagnostics

### `POST /api/v1/integrations/chess_com/check`

Checks a Chess.com profile without requiring authentication. This diagnostic does not verify a challenge or award Aura.

Request:

```json
{
  "username": "Thisanie"
}
```

The response includes `username`, `profile_location`, `rapid_rating`, and `rating_meets_1000`.

## Evidence

### `POST /api/v1/evidence/participation/{participant_id}`

Requires authentication. Submits evidence for the caller's participation. Accepts `multipart/form-data` with optional `explanation`, optional `text_content`, and an optional `file`. The participation must be `ACCEPTED`, `IN_PROGRESS`, or `PAUSED`; submission moves it to `SUBMITTED` with pending verification.

Request:

```json
explanation=I completed the work and published the notes.
text_content=The work is complete.
file=<uploaded PDF, image, or text file>
```

At least one of `text_content` or `file` is required. `explanation` is limited to 5,000 characters and `text_content` to 20,000 characters.

Response `201 Created`: an [Evidence submission](#evidence-submission-object) object.

Returns `404 Not Found` for a participation not owned by the caller and `409 Conflict` when its state cannot accept evidence.

### `POST /api/v1/evidence/participation/{participant_id}/text`

Requires authentication. Submits text-only evidence for an active participation. The challenge must allow `TEXT` evidence and must not require a file. Accepts JSON with required non-whitespace `text_content` (maximum 20,000 characters) and optional `explanation` (maximum 5,000 characters). `explanation` is required when the challenge's evidence configuration sets `requires_explanation` to `true`. The submission enters `PENDING` review and follows the same duplicate-submission and participation-state rules as the multipart evidence endpoint.

Request:

```json
{
  "text_content": "I completed the challenge and learned the key concepts.",
  "explanation": "I followed the challenge instructions."
}
```

Admin evidence responses include the submitted `text_content`; non-admin responses do not expose it.

### `POST /api/v1/evidence/{submission_id}/self-verify`

Requires authentication. Verifies the caller's pending evidence submission. This completes the participation and awards a verified skill named after the challenge if it has not already been awarded.

Response `200 OK`: an [Evidence submission](#evidence-submission-object) object with `status` set to `VERIFIED`, plus `aura_rewarded` and `day_streak` for the completion reward and resulting streak.

Returns `404 Not Found` for a submission not owned by the caller and `409 Conflict` when the submission is no longer pending.

## Daily Quest Evidence Review

### `POST /api/v1/daily-quests/today/evidence`

Requires authentication. Accepts the submitted image or video as a multipart `file`. The response contains the attempt ID, review status, and a message; pending evidence is available to admins through the review endpoints below.

### `GET /api/v1/admin/daily-quests/attempts?status=PENDING_REVIEW`

Requires an admin bearer token. Lists Daily Quest attempts with the requested status. The default status is `PENDING_REVIEW`.

### `GET /api/v1/admin/daily-quests/attempts/{attempt_id}/evidence-url`

Requires an admin bearer token. Returns a temporary URL for viewing the uploaded image or video.

### `POST /api/v1/admin/daily-quests/attempts/{attempt_id}/review`

Requires an admin bearer token. Approves or rejects an evidence submission and optionally records a review note of up to 1,000 characters.

Request:

```json
{
  "decision": "APPROVE",
  "note": "Evidence verified."
}
```

`decision` must be `APPROVE` or `REJECT`. A successful review returns the attempt ID, resulting status, awarded Aura, and day streak.

## Skills

### `GET /api/v1/skills/me`

Requires authentication. Lists the current user's earned skills, newest first.

Response `200 OK`: an array of [User skill](#user-skill-object) objects.

## Object Definitions

### Challenge object

```json
{
  "id": "challenge-id",
  "title": "Build a personal knowledge system",
  "image_url": "https://example.com/knowledge-system.png",
  "resources": [
    {
      "id": "resource-id",
      "title": "Getting Started",
      "url": "https://example.com/guide",
      "resource_type": "LINK",
      "rationale": "Provides the foundation for the challenge.",
      "order_index": 0
    }
  ],
  "slug": "build-a-personal-knowledge-system-a1b2c3d4",
  "short_description": "Create a system for capturing and finding useful knowledge.",
  "full_description": "Define the workflow, choose tools, and create an initial set of notes.",
  "creator_id": "user-id",
  "difficulty_level": "BEGINNER",
  "aura_points": 20,
  "status": "PUBLISHED",
  "visibility": "PUBLIC",
  "estimated_effort_min_minutes": 60,
  "estimated_effort_max_minutes": 180,
  "verification_type": "SELF_REPORTED",
  "created_at": "2026-09-05T12:00:00Z",
  "updated_at": "2026-09-05T12:00:00Z",
  "published_at": "2026-09-05T12:00:00Z"
}
```

### Participation object

```json
{
  "id": "participant-id",
  "challenge_id": "challenge-id",
  "user_id": "user-id",
  "status": "IN_PROGRESS",
  "completion_status": "NOT_COMPLETED",
  "verification_status": "NOT_REQUIRED",
  "started_at": "2026-09-05T12:00:00Z",
  "last_activity_at": "2026-09-05T12:00:00Z",
  "completed_at": null
}
```

### Evidence submission object

```json
{
  "id": "submission-id",
  "challenge_id": "challenge-id",
  "participant_id": "participant-id",
  "user_id": "user-id",
  "status": "PENDING",
  "explanation": "I completed the work and published the notes.",
  "submitted_at": "2026-09-05T12:00:00Z",
  "reviewed_at": null
}
```

### User skill object

```json
{
  "id": "skill-id",
  "user_id": "user-id",
  "source_challenge_id": "challenge-id",
  "skill_name": "Build a personal knowledge system",
  "verification_status": "VERIFIED",
  "earned_at": "2026-09-05T12:00:00Z"
}
```