"use client";

import { useEffect, useRef } from "react";
import { usePathname, useRouter, useSearchParams } from "next/navigation";

import { fetchTrainingLogSources, listTrainingLogEntries } from "@/api/training-log";
import type { TrainingLogDialogState } from "@/components/training-log/TrainingLog";

/**
 * ADR-850: «Πώς πήγε;» and «Γράψε πώς πήγε» open the Journal at
 * `?log_class=<class id>`: the class's entry, new or the one already logged,
 * whose first row is the same «Πώς πήγε το τμήμα;» (ANR pick 6B). The link
 * is used once and leaves the address.
 */
export function useLogClassLink(token: string | null, open: (state: TrainingLogDialogState) => void) {
  const params = useSearchParams();
  const router = useRouter();
  const pathname = usePathname();
  const classId = params.get("log_class");
  const handled = useRef<string | null>(null);

  useEffect(() => {
    if (!token || !classId || handled.current === classId) return;
    handled.current = classId;
    let cancelled = false;

    void (async () => {
      try {
        const [sources, entries] = await Promise.all([fetchTrainingLogSources(token), listTrainingLogEntries(token)]);
        if (cancelled) return;
        const logged = entries.find(
          (entry) => entry.source_type === "class" && entry.source_reference_id === classId && entry.status !== "voided",
        );
        const source = sources.classes.find((item) => item.id === classId);
        if (logged) open({ mode: "edit", entry: logged });
        else if (source)
          open({
            mode: "create",
            source: {
              sourceType: "class",
              referenceId: source.id,
              title: source.title,
              scoreableSections: source.scoreable_sections,
            },
          });
      } catch {
        // The Journal stays as it is; the class can still be logged from Νέα καταχώρηση.
      } finally {
        if (!cancelled) {
          const rest = new URLSearchParams(params.toString());
          rest.delete("log_class");
          const query = rest.toString();
          router.replace(query ? `${pathname}?${query}` : pathname, { scroll: false });
        }
      }
    })();

    return () => {
      cancelled = true;
    };
  }, [token, classId, open, params, pathname, router]);
}
