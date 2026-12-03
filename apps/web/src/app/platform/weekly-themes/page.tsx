import { AuthGuard } from "@/components/auth-guard";
import { PlatformWeeklyThemes } from "@/components/platform/PlatformWeeklyThemes";

export const dynamic = "force-dynamic";

export default function PlatformWeeklyThemesRoute() {
  return (
    <AuthGuard>
      <PlatformWeeklyThemes />
    </AuthGuard>
  );
}
