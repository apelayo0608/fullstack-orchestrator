import { useId, type InputHTMLAttributes } from 'react';
import { cn } from '../lib/cn';

type Props = InputHTMLAttributes<HTMLInputElement> & { label: string; hint?: string; error?: string };

/** Labelled input with hint and field-level error (from ApiError.issues). Never placeholder-only. */
export function Field({ label, hint, error, className, id, ...rest }: Props) {
  const auto = useId();
  const inputId = id ?? auto;
  const describedBy = error ? `${inputId}-error` : hint ? `${inputId}-hint` : undefined;
  return (
    <div className="grid gap-1.5">
      <label htmlFor={inputId} className="text-sm font-medium text-fg">{label}</label>
      <input
        {...rest}
        id={inputId}
        aria-invalid={error ? true : undefined}
        aria-describedby={describedBy}
        className={cn(
          'min-h-11 rounded-ui border border-border bg-surface px-3 text-base text-fg',
          'focus-visible:outline-2 focus-visible:outline-offset-1 focus-visible:outline-focus',
          error && 'border-danger',
          className,
        )}
      />
      {error ? (
        <p id={`${inputId}-error`} className="text-sm text-danger">{error}</p>
      ) : hint ? (
        <p id={`${inputId}-hint`} className="text-sm text-fg-muted">{hint}</p>
      ) : null}
    </div>
  );
}
