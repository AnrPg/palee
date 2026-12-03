"use client";

import Link from "next/link";

import { LoadingLine, NotIncluded } from "@/components/client/ClientPage";
import { hasFeature, IN_PERSON_FEATURES, type ClientFeature } from "@/components/client/entitlement";
import { useClientEntitlement } from "@/components/client/use-client-entitlement";
import { boxChatHref } from "@/components/trials/box-chat-links";
import { useUiTranslations } from "@/i18n/ui";
import { useSelectedMembershipRole } from "@/lib/membership-role";
import { onlineOnly } from "@/lib/role-navigation";

/**
 * Renders its children only when the package includes the feature. If the
 * entitlement cannot be read the page still loads and the API's 403 decides.
 * ADR-980: a feature met in person tells an «Online αθλητής» only why it is
 * not for them, instead of «not in your package».
 */
export function FeatureGate({ feature, children }: { feature: ClientFeature; children: React.ReactNode }) {
  const { entitlement, isLoading, isError } = useClientEntitlement();
  const { membership } = useSelectedMembershipRole();
  if (isLoading) return <LoadingLine />;
  if (IN_PERSON_FEATURES.has(feature) && onlineOnly(membership)) {
    return <OnlineAthleteNotice slug={membership?.organization.slug ?? null} />;
  }
  if (!isError && !hasFeature(entitlement, feature)) return <NotIncluded feature={feature} />;
  return <>{children}</>;
}

function OnlineAthleteNotice({ slug }: { slug: string | null }) {
  const i18n = useUiTranslations();
  return (
    <section className="rounded-2xl p-6 text-center" style={{ background: "var(--panel)", border: "1px solid var(--border)" }}>
      <h2 className="text-lg font-semibold" style={{ color: "var(--text)" }}>
        {i18n("clApptOnlineTitle")}
      </h2>
      <p className="mx-auto mt-2 max-w-md text-sm" style={{ color: "var(--muted)" }}>
        {i18n("clApptOnlineBody")}
      </p>
      {slug ? (
        <Link
          href={boxChatHref(slug, "training")}
          className="mt-4 inline-block rounded-full px-4 py-2 text-sm font-semibold"
          style={{ background: "var(--border)", color: "var(--text)" }}
        >
          {i18n("clApptMessageCoach")}
        </Link>
      ) : null}
    </section>
  );
}
