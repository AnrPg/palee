import { AuthGuard } from "@/components/auth-guard";
import { BoxSchedule } from "@/components/member-app/box/schedule/BoxSchedule";
import { scheduleDeepLink } from "@/components/schedule/deep-link";

export const dynamic = "force-dynamic";

export default async function SchedulePage({
  searchParams,
}: {
  searchParams: Promise<Record<string, string>>;
}) {
  const link = scheduleDeepLink(await searchParams);
  return (
    // «Από κοντά και online» people carry the athlete role too (clientRole
    // prefers it), so the guard lets athletes in: before, the Box tile and tab
    // «Πρόγραμμα» sent them back to the home page (ANR 2026-12-02).
    <AuthGuard roles={["member", "athlete", "admin"]}>
      <BoxSchedule initialOpenSlotId={link.slotId} initialOpenDay={link.day} />
    </AuthGuard>
  );
}
