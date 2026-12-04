import { AuthGuard } from "@/components/auth-guard";
import { PlatformMentionLimits } from "@/components/platform/PlatformMentionLimits";

export const dynamic = "force-dynamic";

export default function PlatformMentionLimitsRoute() {
  return (
    <AuthGuard>
      <PlatformMentionLimits />
    </AuthGuard>
  );
}
