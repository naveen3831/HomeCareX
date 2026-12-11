import React, { useEffect, useState } from 'react';
import { AlertCircle } from 'lucide-react';

interface ToastState {
  message: string;
  top: number;
  left: number;
}

/**
 * Global listener that displays a brief floating toast near any input/textarea
 * whenever the user attempts to type or paste past its `maxLength` limit.
 */
export const MaxLengthToastObserver: React.FC = () => {
  const [toast, setToast] = useState<ToastState | null>(null);

  useEffect(() => {
    let timer: number | undefined;

    const showNearElement = (el: HTMLElement, maxLength: number) => {
      const rect = el.getBoundingClientRect();
      const top = Math.max(8, rect.top - 36);
      const left = Math.min(Math.max(12, rect.left), Math.max(12, window.innerWidth - 260));
      setToast({
        message: `Maximum ${maxLength} characters allowed`,
        top,
        left,
      });
      if (timer) window.clearTimeout(timer);
      timer = window.setTimeout(() => setToast(null), 2000);
    };

    const onKeyDown = (e: KeyboardEvent) => {
      const target = e.target;
      if (!(target instanceof HTMLInputElement || target instanceof HTMLTextAreaElement)) return;
      if (target.maxLength <= 0 || target.readOnly || target.disabled) return;
      if (e.ctrlKey || e.metaKey || e.altKey || e.key.length !== 1) return;

      const selStart = target.selectionStart ?? target.value.length;
      const selEnd = target.selectionEnd ?? target.value.length;
      const hasSelection = selEnd > selStart;
      if (!hasSelection && target.value.length >= target.maxLength) {
        showNearElement(target, target.maxLength);
      }
    };

    const onPaste = (e: ClipboardEvent) => {
      const target = e.target;
      if (!(target instanceof HTMLInputElement || target instanceof HTMLTextAreaElement)) return;
      if (target.maxLength <= 0 || target.readOnly || target.disabled) return;

      const pasted = e.clipboardData?.getData('text') ?? '';
      const selStart = target.selectionStart ?? target.value.length;
      const selEnd = target.selectionEnd ?? target.value.length;
      const nextLength = target.value.length - (selEnd - selStart) + pasted.length;
      if (nextLength > target.maxLength) {
        showNearElement(target, target.maxLength);
      }
    };

    document.addEventListener('keydown', onKeyDown, true);
    document.addEventListener('paste', onPaste, true);
    return () => {
      document.removeEventListener('keydown', onKeyDown, true);
      document.removeEventListener('paste', onPaste, true);
      if (timer) window.clearTimeout(timer);
    };
  }, []);

  if (!toast) return null;

  return (
    <div
      role="status"
      aria-live="polite"
      style={{ top: `${toast.top}px`, left: `${toast.left}px` }}
      className="pointer-events-none fixed z-[120] flex items-center gap-1.5 rounded-lg border border-amber-300 bg-amber-50 px-2.5 py-1 text-xs font-semibold text-amber-900 shadow-md"
    >
      <AlertCircle className="h-3.5 w-3.5 shrink-0 text-amber-600" aria-hidden="true" />
      <span>{toast.message}</span>
    </div>
  );
};

export default MaxLengthToastObserver;
