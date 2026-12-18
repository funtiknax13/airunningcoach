/** Suggestions are optional drafts, never automatic messages or saved RPE. */
export const effortReplies = ['easy', 'moderate', 'hard', 'discomfort'] as const

export function showEffortReplies(
  messages: readonly { role: string; context_type?: string | null }[],
  busy: boolean,
  draft: string,
): boolean {
  const last = messages[messages.length - 1]
  return !busy && !draft.trim() && last?.role === 'ai' && last.context_type === 'auto_analysis'
}
