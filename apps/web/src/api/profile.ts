import { apiRequest } from "@/api/client";
import type { paths } from "@/api/generated/schema";

type ProfilePatch = paths["/api/me/profile"]["patch"];
export type ProfileUpdate = NonNullable<ProfilePatch["requestBody"]>["content"]["application/json"];
export type ProfileUser = NonNullable<ProfilePatch["responses"]["200"]["content"]["application/json"]["user"]> & {
  id: string;
  nickname: string;
  role: string;
  preferred_locale: string;
};

export async function updateProfile(token: string, payload: ProfileUpdate) {
  return apiRequest<{ user: ProfileUser }>("/me/profile", {
    method: "PATCH",
    token,
    body: payload,
  });
}

export async function getAvatarUploadUrl(token: string, file: File) {
  return apiRequest<{
    upload_url: string;
    key: string;
    required_headers: Record<string, string>;
    expires_in: number;
    max_bytes: number;
  }>(
    "/me/avatar/upload-url",
    {
      method: "POST",
      token,
      body: { content_type: file.type, byte_size: file.size },
    },
  );
}

export async function updateAvatar(token: string, avatarKey: string | null) {
  return apiRequest<{ user: { id: string; avatar_url: string | null } }>("/me/avatar", {
    method: "PATCH",
    token,
    body: { avatar_key: avatarKey },
  });
}

export async function searchAllUsers(token: string, query: string) {
  return apiRequest<{ users: Array<{ id: string; nickname: string; role?: string | null }> }>(
    `/me/search/users?q=${encodeURIComponent(query)}`,
    { token },
  );
}

/**
 * ADR-179: tells the API which zone this device is in, so server-written
 * texts (push notifications) can add "your time" when it differs from the
 * organiser's clock. UTC aliases are ignored by the API.
 */
export async function reportMyTimeZone(token: string, timeZone: string) {
  return apiRequest<{ time_zone: string | null }>("/me/time-zone", {
    method: "PUT",
    token,
    body: { time_zone: timeZone },
  });
}

/** ADR-463: staff say whether they also train with Palee (first run, Settings). */
export async function setTrainsWithPalee(token: string, trainsWithPalee: boolean) {
  return apiRequest<{ trains_with_palee: boolean }>("/me/trains-with-palee", {
    method: "PUT",
    token,
    body: { trains_with_palee: trainsWithPalee },
  });
}
