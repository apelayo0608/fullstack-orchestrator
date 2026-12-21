import type { HTMLAttributes } from 'react';
import { cn } from '../lib/cn';

/** Border, no shadow (shadows are for overlays only). Do not nest cards. */
export function Card({ className, ...rest }: HTMLAttributes<HTMLDivElement>) {
  return <div {...rest} className={cn('rounded-ui border border-border bg-surface p-4', className)} />;
}
