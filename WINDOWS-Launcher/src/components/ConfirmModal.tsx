import React from 'react';
import { AlertTriangle } from 'lucide-react';

interface ConfirmModalProps {
  open: boolean;
  title: string;
  message: string;
  warningList?: string[];
  confirmLabel: string;
  cancelLabel?: string;
  destructive?: boolean;
  onConfirm: () => void;
  onCancel: () => void;
}

export const ConfirmModal: React.FC<ConfirmModalProps> = ({
  open,
  title,
  message,
  warningList,
  confirmLabel,
  cancelLabel = 'Anuluj',
  destructive = false,
  onConfirm,
  onCancel,
}) => {
  if (!open) return null;

  return (
    <div
      className="absolute inset-0 z-50 flex items-center justify-center bg-black/72 backdrop-blur-[3px] p-[20px]"
      onClick={onCancel}
    >
      <div
        className="w-full max-w-[420px] rounded-[11px] bg-[#12141a] border border-white/16 shadow-2xl overflow-hidden"
        onClick={(e) => e.stopPropagation()}
      >
        <div className="flex items-start gap-[11px] px-[18px] pt-[16px] pb-[12px]">
          {destructive && (
            <div className="flex items-center justify-center w-[34px] h-[34px] rounded-[8px] bg-red-500/18 border border-red-400/40 shrink-0 mt-[1px]">
              <AlertTriangle className="w-[17px] h-[17px] text-red-400" />
            </div>
          )}
          <div className="flex flex-col gap-[5px] min-w-0">
            <h3 className="text-[14px] font-extrabold text-white leading-snug">{title}</h3>
            <p className="text-[11.5px] text-white/74 leading-relaxed">{message}</p>
            {warningList && warningList.length > 0 && (
              <ul className="mt-[4px] flex flex-col gap-[3px] text-[10.8px] text-red-200/85 bg-red-950/35 border border-red-500/25 rounded-[6px] px-[10px] py-[7px]">
                {warningList.map((item) => (
                  <li key={item} className="leading-snug">
                    • {item}
                  </li>
                ))}
              </ul>
            )}
          </div>
        </div>

        <div className="flex items-center justify-end gap-[8px] px-[18px] py-[11px] bg-black/35 border-t border-white/10">
          <button
            type="button"
            onClick={onCancel}
            className="px-[13px] py-[6px] rounded-[6px] bg-white/[0.08] hover:bg-white/[0.14] border border-white/14 text-[11.5px] font-semibold text-white/88 cursor-pointer transition-colors"
          >
            {cancelLabel}
          </button>
          <button
            type="button"
            onClick={onConfirm}
            className="px-[14px] py-[6px] rounded-[6px] text-[11.5px] font-bold text-white cursor-pointer transition-colors"
            style={{
              background: destructive
                ? 'linear-gradient(to bottom, #ef4444, #b91c1c)'
                : 'linear-gradient(to bottom, #f59e0b, #d97706)',
              border: destructive
                ? '1px solid rgba(252, 165, 165, 0.45)'
                : '1px solid rgba(253, 224, 71, 0.45)',
            }}
          >
            {confirmLabel}
          </button>
        </div>
      </div>
    </div>
  );
};
