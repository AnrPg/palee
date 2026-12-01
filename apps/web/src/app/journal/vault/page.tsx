import { AuthGuard } from "@/components/auth-guard";
import { WodArchive } from "@/components/client/WodArchive";

export const dynamic = "force-dynamic";

/** Ημερολόγιο › «Αρχείο» (ADR-920): the person's «Αρχείο WOD». */
export default function WodArchivePage() {
  return (
    <AuthGuard roles={["member", "athlete"]}>
      <WodArchive />
    </AuthGuard>
  );
}
