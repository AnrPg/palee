import { apiRequest } from "@/api/client";
import type { components } from "@/api/generated/schema";

/**
 * ADR-850 «Πριν & μετά το τμήμα»: the person's «Πώς πήγε;» of a class, the
 * same Journal note whether it was answered on the notification, in the
 * class's log or as the first step of the finish wizard.
 */
export type ClassFeel = components["schemas"]["ClassFeel"];
export type ExecutionClassFeel = components["schemas"]["ExecutionClassFeel"];
export type FeelValue = 1 | 2 | 3;

/** The three answers, in order: 1 «Δύσκολα», 2 «Καλά», 3 «Τέλεια». */
export const CLASS_FEELS: ReadonlyArray<{ value: FeelValue; emoji: string; key: "tough" | "good" | "great" }> = [
  { value: 1, emoji: "😕", key: "tough" },
  { value: 2, emoji: "🙂", key: "good" },
  { value: 3, emoji: "🔥", key: "great" },
];

export const classFeelKey = (classId: string) => ["class-feel", classId] as const;
export const executionClassFeelKey = (executionId: string) => ["class-feel", "execution", executionId] as const;

export function fetchClassFeel(token: string, classId: string) {
  return apiRequest<ClassFeel>(`/me/classes/${encodeURIComponent(classId)}/feel`, { token });
}

export function putClassFeel(token: string, classId: string, feel: FeelValue) {
  return apiRequest<ClassFeel>(`/me/classes/${encodeURIComponent(classId)}/feel`, {
    method: "PUT",
    token,
    body: { feel },
  });
}

/** 404 when the run is not of a class: the wizard then has no such step. */
export function fetchExecutionClassFeel(token: string, executionId: string) {
  return apiRequest<ExecutionClassFeel>(`/executions/${encodeURIComponent(executionId)}/class-feel`, {
    token,
    scope: "account",
  });
}

export function putExecutionClassFeel(token: string, executionId: string, feel: FeelValue) {
  return apiRequest<ExecutionClassFeel>(`/executions/${encodeURIComponent(executionId)}/class-feel`, {
    method: "PUT",
    token,
    scope: "account",
    body: { feel },
  });
}
