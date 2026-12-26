import React from 'react';
import {
  AlertTriangle,
  ExternalLink,
  Package,
  RefreshCw,
  Sparkles,
  X,
} from 'lucide-react';
import { ChangelogSource } from '../types/launcher';
import {
  ChangelogBlock,
  ChangelogInlineSpan,
  ChangelogModalRequest,
  ChangelogSection,
  getChangelogSourceMeta,
  normalizeChangelogVersion,
} from '../utils/changelogParser';

export type ChangelogLoadState =
  | { status: 'loading' }
  | { status: 'loaded'; section: ChangelogSection }
  | { status: 'error'; message: string };

interface ChangelogModalProps {
  request: ChangelogModalRequest | null;
  loadState: ChangelogLoadState;
  animOn: boolean;
  onRetry: () => void;
  onOpenGitHub: (source: ChangelogSource) => void;
  onClose: () => void;
}

const renderInlineSpans = (
  spans: ChangelogInlineSpan[],
  accentColor: string,
  baseClass: string
) => (
  <span className={baseClass}>
    {spans.map((span, idx) => {
      if (span.type === 'bold') {
        return (
          <strong key={idx} className="font-bold text-white/96">
            {span.value}
          </strong>
        );
      }
      if (span.type === 'code') {
        return (
          <code
            key={idx}
            className="font-mono-tabular text-[0.94em] font-semibold px-[3.5px] py-[0.5px] rounded-[3px] bg-white/[0.07]"
            style={{ color: accentColor }}
          >
            {span.value}
          </code>
        );
      }
      return <React.Fragment key={idx}>{span.value}</React.Fragment>;
    })}
  </span>
);

const renderBlock = (block: ChangelogBlock, accentColor: string) => {
  switch (block.type) {
    case 'sectionHeading':
      return (
        <h4
          key={block.id}
          className="text-[12.2px] font-extrabold tracking-tight pt-[5px] pb-[1px] leading-snug"
          style={{ color: accentColor }}
        >
          {block.text}
        </h4>
      );

    case 'subHeading':
      return (
        <h5
          key={block.id}
          className="text-[11.2px] font-bold text-white/94 pt-[3px] leading-snug"
        >
          {block.text}
        </h5>
      );

    case 'bullet':
      return (
        <div key={block.id} className="flex items-start gap-[7px]">
          <span
            className="w-[4.5px] h-[4.5px] rounded-full shrink-0 mt-[6px]"
            style={{ backgroundColor: `${accentColor}dd` }}
          />
          {renderInlineSpans(
            block.spans,
            accentColor,
            'text-[11.2px] text-white/84 leading-[1.45] break-words min-w-0'
          )}
        </div>
      );

    case 'subBullet':
      return (
        <div key={block.id} className="flex items-start gap-[6px] pl-[14px]">
          <span className="w-[4.5px] h-[1.5px] rounded-[1px] bg-white/40 shrink-0 mt-[7.5px]" />
          {renderInlineSpans(
            block.spans,
            accentColor,
            'text-[10.6px] text-white/74 leading-[1.42] break-words min-w-0'
          )}
        </div>
      );

    case 'paragraph':
      return (
        <p key={block.id} className="leading-[1.44] break-words">
          {renderInlineSpans(block.spans, accentColor, 'text-[11px] text-white/76')}
        </p>
      );

    case 'divider':
      return <div key={block.id} className="w-full h-[1px] bg-white/[0.08] my-[4px]" />;
  }
};

export const ChangelogModal: React.FC<ChangelogModalProps> = ({
  request,
  loadState,
  animOn,
  onRetry,
  onOpenGitHub,
  onClose,
}) => {
  if (!request) return null;

  const meta = getChangelogSourceMeta(request.source);
  const accentColor = request.isUltraAccent ? '#7DF040' : '#F5B83D';
  const normalizedTarget = normalizeChangelogVersion(request.targetVersion);

  return (
    <div
      className="absolute inset-0 z-[90] flex items-center justify-center bg-black/76 p-[16px]"
      onClick={onClose}
    >
      <div
        role="dialog"
        aria-modal="true"
        aria-label={meta.modalTitle}
        className="flex flex-col w-[620px] max-w-full h-[415px] rounded-[12px] overflow-hidden shadow-[0_24px_64px_rgba(0,0,0,0.88)]"
        style={{
          background: request.isUltraAccent
            ? 'linear-gradient(145deg, rgba(16, 23, 17, 0.985) 0%, rgba(11, 14, 12, 0.992) 100%)'
            : 'linear-gradient(145deg, rgba(24, 21, 19, 0.985) 0%, rgba(15, 13, 13, 0.992) 100%)',
          border: `1.1px solid ${accentColor}6b`,
        }}
        onClick={(e) => e.stopPropagation()}
      >
        {/* Header */}
        <div className="flex items-center justify-between gap-[10px] px-[16px] py-[12px] bg-black/30 border-b border-white/[0.09] shrink-0">
          <div className="flex items-center gap-[9px] min-w-0">
            <div
              className="flex items-center justify-center w-[28px] h-[28px] rounded-[7px] shrink-0"
              style={{
                backgroundColor: `${accentColor}26`,
                border: `1px solid ${accentColor}73`,
                color: accentColor,
              }}
            >
              {request.source === 'barbelMods' ? (
                <Package className="w-[14px] h-[14px]" />
              ) : (
                <Sparkles className="w-[14px] h-[14px]" />
              )}
            </div>

            <div className="flex flex-col gap-[2px] min-w-0">
              <h3 className="text-[13.5px] font-extrabold text-white/96 leading-tight truncate">
                {meta.modalTitle}
              </h3>

              <div className="flex items-center gap-[6px] min-w-0">
                {loadState.status === 'loaded' ? (
                  <>
                    <span
                      className="font-mono-tabular text-[9.8px] font-bold px-[6px] py-[1px] rounded-[4px] whitespace-nowrap"
                      style={{
                        color: accentColor,
                        backgroundColor: `${accentColor}24`,
                        border: `1px solid ${accentColor}60`,
                      }}
                    >
                      v{loadState.section.version}
                    </span>
                    {loadState.section.date && (
                      <span className="font-mono-tabular text-[9.5px] font-medium text-white/56 whitespace-nowrap">
                        {loadState.section.date}
                      </span>
                    )}
                    {loadState.section.platformBadge && (
                      <span className="text-[9.2px] font-medium text-white/48 truncate">
                        · {loadState.section.platformBadge}
                      </span>
                    )}
                  </>
                ) : normalizedTarget ? (
                  <span
                    className="font-mono-tabular text-[9.8px] font-bold whitespace-nowrap"
                    style={{ color: accentColor }}
                  >
                    v{normalizedTarget}
                  </span>
                ) : (
                  <span className="text-[9.5px] text-white/54 whitespace-nowrap">
                    Najnowsza wersja
                  </span>
                )}
              </div>
            </div>
          </div>

          <button
            type="button"
            onClick={onClose}
            title="Zamknij (ESC)"
            className="flex items-center justify-center w-[26px] h-[26px] rounded-[6px] bg-white/[0.07] hover:bg-white/[0.15] border border-white/14 text-white/70 hover:text-white cursor-pointer shrink-0 transition-colors"
          >
            <X className="w-[13px] h-[13px]" />
          </button>
        </div>

        {/* Scrollable Body */}
        <div className="flex-1 min-h-0 overflow-y-auto px-[16px] py-[12px] custom-scrollbar">
          {loadState.status === 'loading' && (
            <div className="flex flex-col items-center justify-center gap-[10px] h-full text-center">
              <RefreshCw
                className={`w-[20px] h-[20px] ${animOn ? 'anim-spin-fast' : ''}`}
                style={{ color: accentColor }}
              />
              <span className="text-[11.5px] font-semibold text-white/78">
                Pobieranie listy zmian...
              </span>
            </div>
          )}

          {loadState.status === 'error' && (
            <div className="flex flex-col items-center justify-center gap-[10px] h-full px-[24px] text-center">
              <AlertTriangle className="w-[22px] h-[22px] text-red-400" />
              <p className="text-[11.2px] font-medium text-white/80 leading-relaxed max-w-[420px]">
                {loadState.message}
              </p>
              <button
                type="button"
                onClick={onRetry}
                className="spring-btn flex items-center gap-[5px] h-[28px] px-[14px] rounded-[6px] text-[11px] font-bold text-white cursor-pointer"
                style={{
                  backgroundColor: `${accentColor}36`,
                  border: `1px solid ${accentColor}8c`,
                }}
              >
                <RefreshCw className="w-[11px] h-[11px]" />
                <span>Spróbuj ponownie</span>
              </button>
            </div>
          )}

          {loadState.status === 'loaded' && (
            <div className="flex flex-col gap-[6px]">
              {loadState.section.blocks.length === 0 ? (
                <p className="text-[11.2px] text-white/60">
                  Brak szczegółowego opisu dla tej wersji.
                </p>
              ) : (
                loadState.section.blocks.map((block) => renderBlock(block, accentColor))
              )}
            </div>
          )}
        </div>

        {/* Footer */}
        <div className="flex items-center justify-between gap-[10px] px-[16px] py-[10px] bg-black/32 border-t border-white/[0.09] shrink-0">
          <button
            type="button"
            onClick={() => onOpenGitHub(request.source)}
            title="Otwórz pełny plik CHANGELOG.md na GitHubie"
            className="spring-btn flex items-center gap-[5px] h-[28px] px-[11px] rounded-[6px] bg-white/[0.07] hover:bg-white/[0.15] border border-white/16 text-[10.8px] font-bold text-white/90 cursor-pointer whitespace-nowrap"
          >
            <ExternalLink className="w-[11px] h-[11px] shrink-0" />
            <span>Pełny changelog na GitHub</span>
          </button>

          <button
            type="button"
            onClick={onClose}
            className="spring-btn flex items-center justify-center h-[28px] px-[16px] rounded-[6px] text-[11px] font-extrabold text-black cursor-pointer whitespace-nowrap"
            style={{ backgroundColor: accentColor }}
          >
            Zamknij
          </button>
        </div>
      </div>
    </div>
  );
};
