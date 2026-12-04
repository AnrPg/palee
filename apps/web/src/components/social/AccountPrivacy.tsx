"use client";

import { useState } from "react";
import { useMutation, useQueryClient } from "@tanstack/react-query";
import { useTranslations } from "next-intl";

import { setSocialPrivacy, SOCIAL_KEY, SUMMARY_KEY, type SocialPrivacyRequest, type SocialSummary } from "@/api/social";
import { clientErrorMessage } from "@/components/client/errors";
import { useSession } from "@/components/session-provider";
import { useUiTranslations } from "@/i18n/ui";

import { useSocialSummary } from "./use-social";
import { ErrorNotice } from "@/components/ui/ErrorNotice";

/**
 * Κοινοποίηση & ορατότητα › «Ιδιωτικός λογαριασμός» and «Εμφάνιση στην
 * αναζήτηση» (ADR-193 §2, amended 2026-10-25). Public and searchable are the
 * default; a private account makes every follow a request. Searchable also
 * puts you in others' «Ίσως γνωρίζεις»; the third switch brings that card
 * back to your own Αρχική after «Κρύψε τις προτάσεις» (ADR-561). The fourth
 * lets boxes you follow see you and invite you to become a box member
 * (ADR-580, on by default).
 * Going public accepts the requests that are waiting, so with any waiting it
 * asks first; going private again keeps current followers.
 * «Ποιος μπορεί να με κάνει tag» (ADR-1040): everyone, only people you
 * follow, or nobody. Blocked people never can.
 */
export function AccountPrivacySetting() {
  const t = useTranslations("Social");
  const tUi = useUiTranslations();
  const { tokens } = useSession();
  const queryClient = useQueryClient();
  const summary = useSocialSummary();
  const privacy = summary.data?.privacy;
  const privateAccount = privacy?.private_account ?? false;
  const searchable = privacy?.searchable ?? true;
  const suggestions = privacy?.show_follow_suggestions ?? true;
  const boxInvites = privacy?.box_invites ?? true;
  const mentionPolicy = privacy?.mention_policy ?? "everyone";
  const tMentions = useTranslations("Mentions");
  const waiting = summary.data?.requests_count ?? 0;
  const [confirmingPublic, setConfirmingPublic] = useState(false);

  const save = useMutation({
    mutationFn: (body: SocialPrivacyRequest) => setSocialPrivacy(tokens!.access_token, body),
    onSuccess: async (result, body) => {
      setConfirmingPublic(false);
      queryClient.setQueryData<SocialSummary>(SUMMARY_KEY, (current) => (current ? { ...current, privacy: result } : current));
      // Going public accepted the waiting requests: counts and lists move.
      if (body.private_account === false) await queryClient.invalidateQueries({ queryKey: SOCIAL_KEY });
    },
  });

  if (summary.isPending) return <p style={{ color: "var(--dim)" }}>{t("loading")}</p>;
  const disabled = save.isPending || !summary.data;

  function togglePrivate() {
    if (privateAccount && waiting > 0) {
      setConfirmingPublic(true);
      return;
    }
    save.mutate({ private_account: !privateAccount });
  }

  return (
    <div className="space-y-5">
      <div className="space-y-2">
        <Switch
          id="private-account"
          label={t("privateAccountToggle")}
          checked={privateAccount}
          disabled={disabled || confirmingPublic}
          onToggle={togglePrivate}
        />
        <p id="private-account-state" className="text-sm" style={{ color: "var(--muted)" }}>
          {privateAccount ? t("privateAccountOn") : t("privateAccountOff")}
        </p>
        {confirmingPublic ? (
          <div className="space-y-3 rounded-2xl p-4" style={{ background: "var(--panel-raised)", border: "1px solid var(--border)" }}>
            <p className="text-sm" style={{ color: "var(--text)" }}>{t("goPublicConfirm", { count: waiting })}</p>
            <div className="flex flex-wrap gap-2">
              <button
                type="button"
                onClick={() => setConfirmingPublic(false)}
                className="min-h-11 flex-1 rounded-2xl px-4 text-sm font-semibold"
                style={{ border: "1px solid var(--border)", color: "var(--text)" }}
              >
                {t("keepPrivate")}
              </button>
              <button
                type="button"
                disabled={save.isPending}
                onClick={() => save.mutate({ private_account: false })}
                className="min-h-11 flex-1 rounded-2xl px-4 text-sm font-bold disabled:opacity-50"
                style={{ background: "var(--primary)", color: "var(--primary-contrast)" }}
              >
                {t("goPublic")}
              </button>
            </div>
          </div>
        ) : null}
      </div>
      <div className="space-y-2">
        <Switch
          id="searchable"
          label={t("searchableToggle")}
          checked={searchable}
          disabled={disabled}
          onToggle={() => save.mutate({ searchable: !searchable })}
        />
        <p id="searchable-state" className="text-sm" style={{ color: "var(--muted)" }}>
          {/* A private account shows up only to people who already know it (ADR-193 §4). */}
          {!searchable ? t("searchableOff") : privateAccount ? t("searchablePrivate") : t("searchableOn")}
        </p>
      </div>
      <div className="space-y-2">
        <Switch
          id="follow-suggestions"
          label={t("suggestionsToggle")}
          checked={suggestions}
          disabled={disabled}
          onToggle={() => save.mutate({ show_follow_suggestions: !suggestions })}
        />
        <p id="follow-suggestions-state" className="text-sm" style={{ color: "var(--muted)" }}>
          {suggestions ? t("suggestionsOn") : t("suggestionsOff")}
        </p>
      </div>
      <div className="space-y-2">
        <Switch
          id="box-invites"
          label={t("boxInvitesToggle")}
          checked={boxInvites}
          disabled={disabled}
          onToggle={() => save.mutate({ box_invites: !boxInvites })}
        />
        <p id="box-invites-state" className="text-sm" style={{ color: "var(--muted)" }}>
          {boxInvites ? t("boxInvitesOn") : t("boxInvitesOff")}
        </p>
      </div>
      <fieldset className="space-y-2">
        <legend className="text-sm font-semibold" style={{ color: "var(--text)" }}>{tMentions("policyLabel")}</legend>
        <div role="radiogroup" aria-describedby="mention-policy-state" className="flex flex-wrap gap-2">
          {MENTION_POLICIES.map((policy) => (
            <button
              key={policy}
              type="button"
              role="radio"
              aria-checked={mentionPolicy === policy}
              disabled={disabled}
              onClick={() => save.mutate({ mention_policy: policy })}
              className="min-h-11 rounded-full px-4 text-sm font-semibold disabled:opacity-60"
              style={{
                background: mentionPolicy === policy ? "var(--primary)" : "var(--panel-raised)",
                color: mentionPolicy === policy ? "var(--primary-contrast)" : "var(--text)",
                border: "1px solid var(--border)",
              }}
            >
              {tMentions(`policy_${policy}`)}
            </button>
          ))}
        </div>
        <p id="mention-policy-state" className="text-sm" style={{ color: "var(--muted)" }}>
          {tMentions(`policyHint_${mentionPolicy}`)}
        </p>
      </fieldset>
      {save.error ? (
        <ErrorNotice>{clientErrorMessage(save.error, tUi)}</ErrorNotice>
      ) : null}
    </div>
  );
}

const MENTION_POLICIES = ["everyone", "following", "nobody"] as const;

/** The switch used across Κοινοποίηση & ορατότητα (see «Φαίνομαι στο Γύρω μου»). */
function Switch({
  id,
  label,
  checked,
  disabled,
  onToggle,
}: {
  id: string;
  label: string;
  checked: boolean;
  disabled: boolean;
  onToggle: () => void;
}) {
  return (
    <div className="flex items-center justify-between gap-4">
      <span id={`${id}-label`} className="text-sm font-semibold" style={{ color: "var(--text)" }}>
        {label}
      </span>
      <button
        type="button"
        role="switch"
        aria-checked={checked}
        aria-labelledby={`${id}-label`}
        aria-describedby={`${id}-state`}
        disabled={disabled}
        onClick={onToggle}
        className="relative h-8 w-14 shrink-0 rounded-full disabled:opacity-60"
        style={{ background: checked ? "var(--primary)" : "var(--panel-raised)", border: "1px solid var(--border)" }}
      >
        <span
          aria-hidden="true"
          className="absolute top-1 h-5 w-5 rounded-full transition-all"
          style={{ insetInlineStart: checked ? "1.9rem" : "0.25rem", background: checked ? "var(--bg)" : "var(--text)" }}
        />
      </button>
    </div>
  );
}
