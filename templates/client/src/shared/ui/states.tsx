import type { ReactNode } from 'react';
import { cn } from '../lib/cn';
import { Button } from './button';

/** Placeholder block; compose it into the same shape as the loaded content. */
export function Skeleton({ className }: { className?: string }) {
  return <div aria-hidden="true" className={cn('animate-pulse rounded-ui bg-surface-muted motion-reduce:animate-none', className)} />;
}

/** Skeleton rows for a list or table: same count and height as a typical page of data. */
export function ListSkeleton({ rows = 5, rowClassName = 'h-11' }: { rows?: number; rowClassName?: string }) {
  return (
    <div role="status" aria-label="Loading" className="grid gap-2">
      {Array.from({ length: rows }, (_, i) => <Skeleton key={i} className={rowClassName} />)}
    </div>
  );
}

/** Says what goes here and offers the next action, e.g. "No invoices yet" + "Create invoice". */
export function EmptyState({ title, description, action }: { title: string; description?: string; action?: ReactNode }) {
  return (
    <div className="grid justify-items-start gap-2 rounded-ui border border-dashed border-border p-6">
      <p className="font-medium text-fg">{title}</p>
      {description && <p className="text-sm text-fg-muted">{description}</p>}
      {action && <div className="pt-2">{action}</div>}
    </div>
  );
}

/** Inline error in plain words, with a retry. Not a toast. */
export function ErrorState({ message, onRetry }: { message: string; onRetry?: () => void }) {
  return (
    <div role="alert" className="grid justify-items-start gap-3 rounded-ui border border-danger/40 p-4">
      <p className="text-sm text-fg">{message}</p>
      {onRetry && <Button variant="secondary" onClick={onRetry}>Try again</Button>}
    </div>
  );
}
