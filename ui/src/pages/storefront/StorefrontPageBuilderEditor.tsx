import { useMemo, useState, type CSSProperties } from 'react';
import {
  ArrowDown, ArrowRight, ArrowUp, Eye, EyeOff, Image, LayoutTemplate,
  Monitor, MousePointer2, Plus, Smartphone, Sparkles, Trash2, Type,
} from 'lucide-react';

export type StorefrontBlockType = 'hero' | 'text' | 'image' | 'menu' | 'rooms' | 'tour-packages' | 'storefronts' | 'cta';
export type StorefrontContentLayout = 'grid' | 'list' | 'featured' | 'carousel';
export type StorefrontHoverEffect = 'none' | 'lift' | 'scale' | 'glow' | 'reveal';

export interface StorefrontPageBlock {
  id: string;
  type: StorefrontBlockType;
  column: number;
  row: number;
  columnSpan: number;
  rowSpan: number;
  title: string | null;
  text: string | null;
  imageUrl: string | null;
  buttonLabel: string | null;
  buttonUrl: string | null;
  productCategory: string | null;
  contentLayout?: StorefrontContentLayout;
  columns?: number;
  hoverEffect?: StorefrontHoverEffect;
  backgroundColor?: string | null;
  textColor?: string | null;
  alignment?: 'left' | 'center' | 'right';
  borderRadius?: number;
}

export interface StorefrontPageSection {
  id: string;
  name: string;
  visible: boolean;
  blocks: StorefrontPageBlock[];
}

export interface StorefrontPageBuilder {
  version: number;
  sections: StorefrontPageSection[];
  theme?: {
    backgroundColor?: string;
    backgroundImageUrl?: string | null;
    primaryColor?: string | null;
    wallpaperPosition?: 'center' | 'top' | 'bottom';
    wallpaperFit?: 'cover' | 'contain';
    overlayOpacity?: number;
    fontFamily?: 'sans' | 'serif' | 'display';
    contentWidth?: '960px' | '1200px' | '1440px' | '100%';
  };
}

type Viewport = 'desktop' | 'mobile';

const blockOptions: { type: StorefrontBlockType; label: string; description: string; icon: typeof Type }[] = [
  { type: 'hero', label: 'Hero', description: 'A lead message with an optional image and button.', icon: Sparkles },
  { type: 'text', label: 'Text', description: 'A short story or helpful note.', icon: Type },
  { type: 'image', label: 'Image', description: 'A visual break for your page.', icon: Image },
  { type: 'menu', label: 'Menu', description: 'Live products from your menu.', icon: LayoutTemplate },
  { type: 'rooms', label: 'Rooms', description: 'Live room and accommodation listings.', icon: LayoutTemplate },
  { type: 'tour-packages', label: 'Tour packages', description: 'Live tours and experiences.', icon: Sparkles },
  { type: 'storefronts', label: 'Storefront directory', description: 'Marketplace listings from tenant storefronts.', icon: LayoutTemplate },
  { type: 'cta', label: 'Call to action', description: 'A clear next step for customers.', icon: MousePointer2 },
];

function createId() {
  return crypto.randomUUID();
}

function createBlock(type: StorefrontBlockType): StorefrontPageBlock {
  const defaults: Record<StorefrontBlockType, Pick<StorefrontPageBlock, 'title' | 'text' | 'columnSpan' | 'rowSpan'>> = {
    hero: { title: 'Welcome to our store', text: 'A good place to introduce what makes your food special.', columnSpan: 12, rowSpan: 5 },
    text: { title: 'A little about us', text: 'Share a short story, a service note, or something useful for customers.', columnSpan: 12, rowSpan: 4 },
    image: { title: 'A taste of what we do', text: null, columnSpan: 6, rowSpan: 5 },
    menu: { title: 'Popular today', text: null, columnSpan: 12, rowSpan: 8 },
    rooms: { title: 'Stay with us', text: null, columnSpan: 12, rowSpan: 8 },
    'tour-packages': { title: 'Explore experiences', text: null, columnSpan: 12, rowSpan: 8 },
    storefronts: { title: 'Discover local businesses', text: null, columnSpan: 12, rowSpan: 8 },
    cta: { title: 'Ready to order?', text: 'Explore the menu and find something you will love.', columnSpan: 6, rowSpan: 4 },
  };
  const preset = defaults[type];
  return {
    id: createId(), type, column: 0, row: 0,
    columnSpan: preset.columnSpan, rowSpan: preset.rowSpan,
    title: preset.title, text: preset.text, imageUrl: null,
    buttonLabel: type === 'cta' || type === 'hero' ? 'Browse the menu' : null,
    buttonUrl: type === 'cta' || type === 'hero' ? '#menu' : null,
    productCategory: null,
    contentLayout: 'grid', columns: type === 'menu' || type === 'rooms' || type === 'tour-packages' || type === 'storefronts' ? 3 : 1,
    hoverEffect: 'lift', backgroundColor: null, textColor: null, alignment: 'left', borderRadius: 16,
  };
}

export function createDefaultPageBuilder(): StorefrontPageBuilder {
  const hero = createBlock('hero');
  const menu = createBlock('menu');
  return {
    version: 1,
    theme: { backgroundColor: '#f7f5f0', wallpaperPosition: 'center', wallpaperFit: 'cover', overlayOpacity: 18, fontFamily: 'sans', contentWidth: '1200px' },
    sections: [
      { id: createId(), name: 'Welcome', visible: true, blocks: [hero] },
      { id: createId(), name: 'Menu', visible: true, blocks: [menu] },
    ],
  };
}

export function createDefaultMarketplaceBuilder(): StorefrontPageBuilder {
  const hero = createBlock('hero');
  hero.title = 'Find your next favorite place';
  hero.text = 'Explore independent restaurants, stays, and local experiences.';
  const directory = createBlock('storefronts');
  return {
    version: 1,
    theme: { backgroundColor: '#f8fafc', primaryColor: '#4f46e5', wallpaperPosition: 'center', wallpaperFit: 'cover', overlayOpacity: 0, fontFamily: 'sans', contentWidth: '1200px' },
    sections: [
      { id: createId(), name: 'Welcome', visible: true, blocks: [hero] },
      { id: createId(), name: 'Explore storefronts', visible: true, blocks: [directory] },
    ],
  };
}

function blockLabel(type: StorefrontBlockType) {
  return blockOptions.find(option => option.type === type)?.label ?? type;
}

function blockPosition(block: StorefrontPageBlock): CSSProperties {
  return {
    gridColumn: `${block.column + 1} / span ${block.columnSpan}`,
    gridRow: `${block.row + 1} / span ${block.rowSpan}`,
  };
}

function PreviewBlock({ block, selected, viewport, onSelect }: {
  block: StorefrontPageBlock;
  selected: boolean;
  viewport: Viewport;
  onSelect: () => void;
}) {
  const hoverClass = block.hoverEffect === 'scale' ? 'hover:scale-[1.02]' : block.hoverEffect === 'lift' ? 'hover:-translate-y-1 hover:shadow-lg' : block.hoverEffect === 'glow' ? 'hover:shadow-[0_0_24px_rgba(99,102,241,0.22)]' : '';
  const style: CSSProperties = {
    ...(viewport === 'mobile' ? { gridColumn: '1 / -1', gridRow: 'auto' } : blockPosition(block)),
    backgroundColor: block.backgroundColor || (block.type === 'hero' ? 'var(--preview-soft, #eef2ff)' : '#fff'),
    color: block.textColor || '#111827',
    borderRadius: `${block.borderRadius ?? 16}px`,
    textAlign: block.alignment ?? 'left',
  };

  return (
    <button
      type="button"
      onClick={onSelect}
      aria-pressed={selected}
      aria-label={`Edit ${blockLabel(block.type)} block: ${block.title || 'Untitled'}`}
      style={style}
      className={`group min-w-0 border p-4 transition duration-200 focus-visible:outline focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-brand-600 ${
        selected ? 'border-brand-600 ring-2 ring-brand-600/20' : 'border-gray-200 hover:border-gray-400'
      }`}
    >
      {block.imageUrl && (
        <img src={block.imageUrl} alt={block.title ?? ''} className="mb-3 max-h-40 w-full rounded-lg object-cover" />
      )}
      {!block.imageUrl && block.type === 'hero' && (
        <div className="mb-3 flex h-20 items-center justify-center rounded-lg bg-brand-100/70 text-brand-700">
          <Sparkles size={24} aria-hidden="true" />
        </div>
      )}
      {block.title && <span className="block text-lg font-semibold text-gray-900">{block.title}</span>}
      {block.text && <span className="mt-2 block whitespace-pre-wrap text-sm leading-6 text-gray-700">{block.text}</span>}
      {['menu', 'rooms', 'tour-packages', 'storefronts'].includes(block.type) && <div className={`mt-4 gap-2 ${block.contentLayout === 'carousel' ? 'flex overflow-x-auto' : 'grid'}`} style={block.contentLayout === 'carousel' ? undefined : { gridTemplateColumns: block.contentLayout === 'list' ? 'minmax(0, 1fr)' : `repeat(${block.contentLayout === 'featured' ? 1 : Math.max(1, Math.min(4, block.columns ?? 3))}, minmax(0, 1fr))` }}>
        {[1, 2, 3].slice(0, block.contentLayout === 'featured' ? 1 : undefined).map(item => <span key={item} style={block.contentLayout === 'carousel' ? { flex: '0 0 72%' } : undefined} className={`group/catalog min-w-0 flex min-h-14 items-center gap-2 rounded-lg border border-dashed border-gray-300 bg-white/70 p-2 text-xs text-gray-500 transition duration-200 ${hoverClass} ${block.contentLayout === 'list' ? 'text-left' : 'flex-col justify-center text-center'}`}>
          <span className="flex h-8 w-8 items-center justify-center rounded-md bg-gray-100"><LayoutTemplate size={15} /></span>
          <span>{block.type === 'menu' ? 'Menu item' : block.type === 'rooms' ? 'Room listing' : block.type === 'tour-packages' ? 'Tour experience' : 'Storefront listing'}</span>
          {block.hoverEffect === 'reveal' && <span className="max-h-0 overflow-hidden opacity-0 transition-all group-hover/catalog:max-h-10 group-hover/catalog:opacity-100">Details preview</span>}
        </span>)}
      </div>}
      {block.buttonLabel && block.buttonUrl && (
        <span className="mt-4 inline-flex rounded-lg bg-brand-600 px-4 py-2 text-sm font-semibold text-white" style={block.type === 'hero' || block.type === 'cta' ? { backgroundColor: 'var(--preview-brand)' } : undefined}>
          {block.buttonLabel}
        </span>
      )}
      <span className="sr-only">Select to edit</span>
    </button>
  );
}

export function StorefrontPageBuilderEditor({
  value,
  onChange,
  shopName,
  tagline,
  logoUrl,
  bannerImageUrl,
  primaryColor,
  wallpaperUrl,
  mode = 'storefront',
}: {
  value: StorefrontPageBuilder;
  onChange: (page: StorefrontPageBuilder) => void;
  shopName?: string | null;
  tagline?: string | null;
  logoUrl?: string | null;
  bannerImageUrl?: string | null;
  primaryColor?: string | null;
  wallpaperUrl?: string | null;
  mode?: 'storefront' | 'marketplace';
}) {
  const [selectedSectionId, setSelectedSectionId] = useState(value.sections[0]?.id ?? '');
  const [selectedBlockId, setSelectedBlockId] = useState<string | null>(value.sections[0]?.blocks[0]?.id ?? null);
  const [viewport, setViewport] = useState<Viewport>('desktop');
  const [showLayout, setShowLayout] = useState(true);

  const selectedSection = useMemo(
    () => value.sections.find(section => section.id === selectedSectionId) ?? value.sections[0] ?? null,
    [selectedSectionId, value.sections],
  );
  const selectedBlock = selectedSection?.blocks.find(block => block.id === selectedBlockId) ?? selectedSection?.blocks[0] ?? null;
  const inputClass = 'mt-1 w-full rounded-lg border border-gray-300 bg-white px-3 py-2 text-sm text-gray-900 focus:border-brand-600 focus:outline-none focus:ring-2 focus:ring-brand-600/20';
  const labelClass = 'block text-xs font-semibold text-gray-700';
  const pageTheme = value.theme ?? {};
  const effectivePrimaryColor = (mode === 'marketplace' ? pageTheme.primaryColor ?? primaryColor : primaryColor ?? pageTheme.primaryColor) ?? '#4f46e5';
  const effectiveWallpaper = wallpaperUrl ?? pageTheme.backgroundImageUrl ?? '';

  function updateTheme(patch: NonNullable<StorefrontPageBuilder['theme']>) {
    onChange({ ...value, theme: { ...value.theme, ...patch } });
  }

  function updateSection(sectionId: string, patch: Partial<StorefrontPageSection>) {
    onChange({ ...value, sections: value.sections.map(section => section.id === sectionId ? { ...section, ...patch } : section) });
  }

  function updateBlock(blockId: string, patch: Partial<StorefrontPageBlock>) {
    if (!selectedSection) return;
    updateSection(selectedSection.id, {
      blocks: selectedSection.blocks.map(block => block.id === blockId ? { ...block, ...patch } : block),
    });
  }

  function addSection() {
    if (value.sections.length >= 20) return;
    const section: StorefrontPageSection = { id: createId(), name: 'New section', visible: true, blocks: [] };
    onChange({ ...value, sections: [...value.sections, section] });
    setSelectedSectionId(section.id);
    setSelectedBlockId(null);
  }

  function moveSection(index: number, direction: -1 | 1) {
    const target = index + direction;
    if (target < 0 || target >= value.sections.length) return;
    const sections = [...value.sections];
    [sections[index], sections[target]] = [sections[target]!, sections[index]!];
    onChange({ ...value, sections });
  }

  function removeSection(sectionId: string) {
    if (!window.confirm('Remove this section and all of its blocks?')) return;
    const sections = value.sections.filter(section => section.id !== sectionId);
    onChange({ ...value, sections });
    const next = sections[0] ?? null;
    setSelectedSectionId(next?.id ?? '');
    setSelectedBlockId(next?.blocks[0]?.id ?? null);
  }

  function addBlock(type: StorefrontBlockType) {
    if (!selectedSection || selectedSection.blocks.length >= 20) return;
    const block = createBlock(type);
    const nextRow = selectedSection.blocks.reduce((max, existing) => Math.max(max, existing.row + existing.rowSpan), 0);
    block.row = Math.min(nextRow, 20 - block.rowSpan);
    updateSection(selectedSection.id, { blocks: [...selectedSection.blocks, block] });
    setSelectedBlockId(block.id);
  }

  function moveBlock(index: number, direction: -1 | 1) {
    if (!selectedSection) return;
    const target = index + direction;
    if (target < 0 || target >= selectedSection.blocks.length) return;
    const blocks = [...selectedSection.blocks];
    [blocks[index], blocks[target]] = [blocks[target]!, blocks[index]!];
    // Keep the visual order in sync with the accessible block list.
    let row = 0;
    const arranged = blocks.map(block => {
      const safeRow = Math.min(row, 20 - block.rowSpan);
      const next = { ...block, row: safeRow };
      row = safeRow + block.rowSpan + 1;
      return next;
    });
    updateSection(selectedSection.id, { blocks: arranged });
  }

  function removeBlock(blockId: string) {
    if (!selectedSection) return;
    const blocks = selectedSection.blocks.filter(block => block.id !== blockId);
    updateSection(selectedSection.id, { blocks });
    setSelectedBlockId(blocks[0]?.id ?? null);
  }

  const safeWallpaper = (() => {
    if (!effectiveWallpaper) return '';
    if (effectiveWallpaper.startsWith('/') && !effectiveWallpaper.startsWith('//') && !effectiveWallpaper.includes('\\')) return effectiveWallpaper.replace(/"/g, '%22');
    try {
      const parsed = new URL(effectiveWallpaper);
      return parsed.protocol === 'https:' ? parsed.href : '';
    } catch { return ''; }
  })();
  const overlay = Math.max(0, Math.min(90, pageTheme.overlayOpacity ?? 18)) / 100;
  const previewStyle = {
    '--preview-brand': effectivePrimaryColor,
    backgroundColor: pageTheme.backgroundColor || '#f7f5f0',
    backgroundImage: safeWallpaper ? `linear-gradient(rgba(255,255,255,${overlay}), rgba(255,255,255,${overlay})), url("${safeWallpaper}")` : undefined,
    backgroundSize: pageTheme.wallpaperFit ?? 'cover',
    backgroundPosition: pageTheme.wallpaperPosition ?? 'center',
    backgroundRepeat: 'no-repeat',
    fontFamily: pageTheme.fontFamily === 'serif' ? 'Georgia, serif' : pageTheme.fontFamily === 'display' ? 'Trebuchet MS, sans-serif' : 'system-ui, sans-serif',
  } as CSSProperties;

  return (
    <section aria-labelledby="builder-title" className="overflow-hidden rounded-2xl border border-gray-200 bg-white shadow-sm">
      <div className="flex flex-wrap items-center justify-between gap-4 border-b border-gray-200 px-5 py-4 sm:px-6">
        <div>
          <div className="flex items-center gap-2">
            <Sparkles className="text-brand-600" size={19} aria-hidden="true" />
            <h2 id="builder-title" className="text-lg font-semibold text-gray-900">{mode === 'marketplace' ? 'Marketplace page' : 'Storefront page'}</h2>
          </div>
          <p className="mt-1 text-sm text-gray-600">Arrange sections, add content, and preview the page as customers will see it.</p>
        </div>
        <button
          type="button"
          onClick={addSection}
          disabled={value.sections.length >= 20}
          className="inline-flex min-h-10 items-center gap-2 rounded-lg border border-gray-300 bg-white px-3 py-2 text-sm font-semibold text-gray-800 hover:bg-gray-50 disabled:cursor-not-allowed disabled:opacity-50"
        >
          <Plus size={16} aria-hidden="true" /> Add section
        </button>
      </div>

      <div className="border-b border-gray-200 bg-gray-50/70 px-4 py-4 sm:px-6">
        <div className="mb-3">
          <h3 className="text-sm font-semibold text-gray-900">Store design</h3>
          <p className="mt-0.5 text-xs text-gray-500">Set the page atmosphere, brand palette, type, and content width. These update the preview immediately.</p>
        </div>
        <div className="grid gap-3 sm:grid-cols-2 xl:grid-cols-4">
          <label className={labelClass}>Page background colour<input className={`${inputClass} h-10 p-1`} type="color" value={pageTheme.backgroundColor ?? '#f7f5f0'} onChange={event => updateTheme({ backgroundColor: event.target.value })} /></label>
          <label className={labelClass}>Brand colour<input className={`${inputClass} h-10 p-1`} type="color" value={effectivePrimaryColor} onChange={event => updateTheme({ primaryColor: event.target.value })} /></label>
          <label className={`${labelClass} sm:col-span-2`}>Wallpaper URL<input className={inputClass} type="url" maxLength={500} value={effectiveWallpaper} onChange={event => updateTheme({ backgroundImageUrl: event.target.value || null })} placeholder="https://… or uploaded image path" /></label>
          <label className={labelClass}>Wallpaper fit<select className={inputClass} value={pageTheme.wallpaperFit ?? 'cover'} onChange={event => updateTheme({ wallpaperFit: event.target.value as 'cover' | 'contain' })}><option value="cover">Cover the page</option><option value="contain">Show the full image</option></select></label>
          <label className={labelClass}>Wallpaper position<select className={inputClass} value={pageTheme.wallpaperPosition ?? 'center'} onChange={event => updateTheme({ wallpaperPosition: event.target.value as 'center' | 'top' | 'bottom' })}><option value="center">Center</option><option value="top">Top</option><option value="bottom">Bottom</option></select></label>
          <label className={labelClass}>Wallpaper wash <span className="font-normal text-gray-500">{pageTheme.overlayOpacity ?? 18}%</span><input className={`${inputClass} px-0`} type="range" min={0} max={90} value={pageTheme.overlayOpacity ?? 18} onChange={event => updateTheme({ overlayOpacity: Number(event.target.value) })} /></label>
          <label className={labelClass}>Typography<select className={inputClass} value={pageTheme.fontFamily ?? 'sans'} onChange={event => updateTheme({ fontFamily: event.target.value as 'sans' | 'serif' | 'display' })}><option value="sans">Modern sans</option><option value="serif">Editorial serif</option><option value="display">Rounded display</option></select></label>
          <label className={labelClass}>Content width<select className={inputClass} value={pageTheme.contentWidth ?? '1200px'} onChange={event => updateTheme({ contentWidth: event.target.value as '960px' | '1200px' | '1440px' | '100%' })}><option value="960px">Compact · 960 px</option><option value="1200px">Standard · 1200 px</option><option value="1440px">Wide · 1440 px</option><option value="100%">Full width</option></select></label>
        </div>
      </div>

      <div className="grid min-w-0 lg:grid-cols-[230px_minmax(0,1fr)]">
        <aside className="border-b border-gray-200 bg-gray-50/70 p-4 lg:border-b-0 lg:border-r">
          <div className="mb-3 flex items-center justify-between">
            <h3 className="text-xs font-bold uppercase tracking-wide text-gray-500">{mode === 'marketplace' ? 'Marketplace structure' : 'Page structure'}</h3>
            <span className="text-xs tabular-nums text-gray-500">{value.sections.length}/20</span>
          </div>
          <nav aria-label="Storefront sections" className="space-y-2">
            {value.sections.map((section, index) => {
              const active = selectedSection?.id === section.id;
              return (
                <div key={section.id} className={`rounded-xl border p-2 ${active ? 'border-brand-300 bg-white shadow-sm' : 'border-transparent hover:border-gray-200 hover:bg-white'}`}>
                  <div className="flex items-start gap-1">
                    <button
                      type="button"
                      onClick={() => { setSelectedSectionId(section.id); setSelectedBlockId(section.blocks[0]?.id ?? null); }}
                      aria-current={active ? 'true' : undefined}
                      className="min-w-0 flex-1 rounded-md px-2 py-1.5 text-left"
                    >
                      <span className="block truncate text-sm font-semibold text-gray-900">{section.name || 'Untitled section'}</span>
                      <span className="mt-0.5 block text-xs text-gray-500">{section.blocks.length} {section.blocks.length === 1 ? 'block' : 'blocks'}</span>
                    </button>
                    <div className="flex shrink-0 flex-col">
                      <button type="button" onClick={() => moveSection(index, -1)} disabled={index === 0} aria-label={`Move ${section.name || 'section'} up`} className="rounded p-1 text-gray-500 hover:bg-gray-100 disabled:opacity-30"><ArrowUp size={14} /></button>
                      <button type="button" onClick={() => moveSection(index, 1)} disabled={index === value.sections.length - 1} aria-label={`Move ${section.name || 'section'} down`} className="rounded p-1 text-gray-500 hover:bg-gray-100 disabled:opacity-30"><ArrowDown size={14} /></button>
                    </div>
                  </div>
                  <div className="mt-1 flex items-center justify-between px-2">
                    <span className={`inline-flex items-center gap-1 text-[11px] ${section.visible ? 'text-green-700' : 'text-gray-500'}`}>
                      {section.visible ? <Eye size={12} /> : <EyeOff size={12} />}{section.visible ? 'Visible' : 'Hidden'}
                    </span>
                    <button type="button" onClick={() => updateSection(section.id, { visible: !section.visible })} className="rounded px-1.5 py-1 text-[11px] font-medium text-gray-600 hover:bg-gray-100">
                      {section.visible ? 'Hide' : 'Show'}
                    </button>
                  </div>
                </div>
              );
            })}
          </nav>
          {value.sections.length === 0 && (
            <div className="rounded-xl border border-dashed border-gray-300 p-4 text-center">
              <LayoutTemplate className="mx-auto text-gray-400" size={22} aria-hidden="true" />
              <p className="mt-2 text-sm font-medium text-gray-800">Start with a section</p>
              <p className="mt-1 text-xs text-gray-500">Sections organize the content on your storefront.</p>
              <button type="button" onClick={addSection} className="mt-3 text-xs font-semibold text-brand-700">Add your first section</button>
            </div>
          )}
        </aside>

        <div className="min-w-0">
          {selectedSection ? (
            <>
              <div className="flex flex-wrap items-end gap-3 border-b border-gray-200 px-4 py-4 sm:px-5">
                <label className={`${labelClass} min-w-48 flex-1`}>
                  Section name
                  <input className={inputClass} maxLength={100} value={selectedSection.name} onChange={event => updateSection(selectedSection.id, { name: event.target.value })} />
                </label>
                <button type="button" onClick={() => removeSection(selectedSection.id)} className="inline-flex min-h-10 items-center gap-2 rounded-lg px-3 text-sm font-medium text-red-700 hover:bg-red-50">
                  <Trash2 size={15} aria-hidden="true" /> Remove section
                </button>
              </div>

              <div className="grid min-w-0 xl:grid-cols-[minmax(0,1fr)_310px]">
                <div className="min-w-0 border-b border-gray-200 p-4 sm:p-5 xl:border-b-0 xl:border-r">
                  <div className="mb-4 flex flex-wrap items-center justify-between gap-3">
                    <div>
                      <h3 className="text-sm font-semibold text-gray-900">Live preview</h3>
                      <p className="mt-0.5 text-xs text-gray-500">Select a block in the preview to edit it.</p>
                    </div>
                    <div className="inline-flex rounded-lg border border-gray-200 bg-gray-50 p-1" role="group" aria-label="Preview size">
                      <button type="button" aria-pressed={viewport === 'desktop'} onClick={() => setViewport('desktop')} className={`inline-flex min-h-9 items-center gap-1.5 rounded-md px-2.5 text-xs font-semibold ${viewport === 'desktop' ? 'bg-white text-gray-900 shadow-sm' : 'text-gray-600'}`}>
                        <Monitor size={15} aria-hidden="true" /> Desktop
                      </button>
                      <button type="button" aria-pressed={viewport === 'mobile'} onClick={() => setViewport('mobile')} className={`inline-flex min-h-9 items-center gap-1.5 rounded-md px-2.5 text-xs font-semibold ${viewport === 'mobile' ? 'bg-white text-gray-900 shadow-sm' : 'text-gray-600'}`}>
                        <Smartphone size={15} aria-hidden="true" /> Mobile
                      </button>
                    </div>
                  </div>

                  <div className="overflow-auto rounded-2xl border border-gray-200 bg-gray-100 p-3 sm:p-5">
                    <div
                      style={{ ...previewStyle, width: viewport === 'mobile' ? 375 : '100%', maxWidth: viewport === 'mobile' ? '100%' : pageTheme.contentWidth ?? '1200px' }}
                      className="mx-auto overflow-hidden rounded-xl border border-gray-200 bg-white shadow-sm"
                    >
                      <div className="flex min-h-14 items-center gap-3 border-b border-gray-100 px-4 py-3">
                        {logoUrl ? <img src={logoUrl} alt="" className="h-9 w-9 rounded-lg object-cover" /> : <span className="flex h-9 w-9 items-center justify-center rounded-lg bg-brand-50 text-brand-700"><Sparkles size={17} /></span>}
                        <div className="min-w-0">
                          <p className="truncate text-sm font-bold text-gray-900">{shopName || (mode === 'marketplace' ? 'Marketplace' : 'Your store name')}</p>
                          {tagline && <p className="truncate text-xs text-gray-500">{tagline}</p>}
                        </div>
                        <span className="ml-auto shrink-0 rounded-lg bg-gray-100 px-2.5 py-1.5 text-[11px] font-semibold text-gray-600">Menu</span>
                      </div>
                      {bannerImageUrl && <img src={bannerImageUrl} alt="Store banner" className="h-28 w-full object-cover sm:h-36" />}
                      <div className="px-3 py-4 sm:px-5">
                        {value.sections.filter(section => section.visible).map(section => (
                          <section key={section.id} className="mb-5">
                            <h3 className="mb-3 text-base font-semibold text-gray-900">{section.name || 'Untitled section'}</h3>
                            <div style={{
                              gridTemplateColumns: viewport === 'mobile' ? 'minmax(0, 1fr)' : 'repeat(12, minmax(0, 1fr))',
                              gridAutoRows: 'minmax(22px, auto)',
                            }} className="grid gap-2">
                              {section.blocks.map(block => (
                                <PreviewBlock
                                  key={block.id}
                                  block={block}
                                  selected={selectedBlock?.id === block.id}
                                  viewport={viewport}
                                  onSelect={() => { setSelectedSectionId(section.id); setSelectedBlockId(block.id); }}
                                />
                              ))}
                              {section.blocks.length === 0 && <div className="col-span-12 rounded-lg border border-dashed border-gray-300 p-5 text-center text-xs text-gray-500">No blocks in this section yet.</div>}
                            </div>
                          </section>
                        ))}
                        {value.sections.every(section => !section.visible) && <div className="rounded-lg border border-dashed border-gray-300 p-8 text-center"><p className="text-sm font-medium text-gray-800">No visible sections</p><p className="mt-1 text-xs text-gray-500">Show a section to add content to the customer page.</p></div>}
                        {!selectedSection.visible && <div className="rounded-lg border border-dashed border-amber-300 bg-amber-50 p-4 text-center text-xs text-amber-800">“{selectedSection.name || 'Untitled section'}” is hidden from customers.</div>}
                      </div>
                    </div>
                  </div>

                  <div className="mt-5">
                    <div className="mb-3 flex items-center justify-between gap-2">
                      <div>
                        <h3 className="text-sm font-semibold text-gray-900">Blocks in this section</h3>
                        <p className="mt-0.5 text-xs text-gray-500">Choose a block to edit, or add another one.</p>
                      </div>
                      <span className="text-xs tabular-nums text-gray-500">{selectedSection.blocks.length}/20</span>
                    </div>
                    <div className="grid gap-2 sm:grid-cols-2 2xl:grid-cols-3">
                      {selectedSection.blocks.map((block, index) => {
                        const option = blockOptions.find(item => item.type === block.type)!;
                        const Icon = option.icon;
                        const active = selectedBlock?.id === block.id;
                        return (
                          <div key={block.id} className={`flex min-w-0 items-center gap-2 rounded-xl border p-2 ${active ? 'border-brand-300 bg-brand-50/60' : 'border-gray-200 bg-white'}`}>
                            <button type="button" onClick={() => setSelectedBlockId(block.id)} aria-pressed={active} className="flex min-w-0 flex-1 items-center gap-2 text-left">
                              <span className="flex h-8 w-8 shrink-0 items-center justify-center rounded-lg bg-gray-100 text-gray-600"><Icon size={15} /></span>
                              <span className="min-w-0"><span className="block truncate text-xs font-semibold text-gray-900">{block.title || blockLabel(block.type)}</span><span className="block text-[11px] text-gray-500">{blockLabel(block.type)}</span></span>
                            </button>
                            <div className="flex shrink-0">
                              <button type="button" onClick={() => moveBlock(index, -1)} disabled={index === 0} aria-label={`Move ${block.title || blockLabel(block.type)} up`} className="rounded p-1 text-gray-500 hover:bg-gray-100 disabled:opacity-30"><ArrowUp size={14} /></button>
                              <button type="button" onClick={() => moveBlock(index, 1)} disabled={index === selectedSection.blocks.length - 1} aria-label={`Move ${block.title || blockLabel(block.type)} down`} className="rounded p-1 text-gray-500 hover:bg-gray-100 disabled:opacity-30"><ArrowDown size={14} /></button>
                            </div>
                          </div>
                        );
                      })}
                    </div>
                    <div className="mt-3 flex flex-wrap gap-2">
                      {blockOptions.filter(option => mode === 'marketplace' || option.type !== 'storefronts').map(option => {
                        const Icon = option.icon;
                        return (
                          <button key={option.type} type="button" onClick={() => addBlock(option.type)} disabled={selectedSection.blocks.length >= 20} title={option.description} className="inline-flex min-h-10 items-center gap-2 rounded-lg border border-gray-200 bg-white px-3 text-xs font-semibold text-gray-700 hover:border-gray-300 hover:bg-gray-50 disabled:cursor-not-allowed disabled:opacity-50">
                            <Icon size={14} aria-hidden="true" /> {option.label}
                          </button>
                        );
                      })}
                    </div>
                  </div>
                </div>

                <aside aria-label="Block settings" className="min-w-0 bg-gray-50/70 p-4 sm:p-5">
                  {selectedBlock ? (
                    <>
                      <div className="mb-4 flex items-start justify-between gap-2">
                        <div>
                          <h3 className="text-sm font-semibold text-gray-900">Edit {blockLabel(selectedBlock.type)}</h3>
                          <p className="mt-0.5 text-xs text-gray-500">Changes update the preview immediately.</p>
                        </div>
                        <button type="button" onClick={() => removeBlock(selectedBlock.id)} aria-label={`Remove ${blockLabel(selectedBlock.type)} block`} className="rounded-lg p-2 text-red-700 hover:bg-red-50"><Trash2 size={16} /></button>
                      </div>
                      <div className="space-y-4">
                        <label className={labelClass}>Heading<input className={inputClass} maxLength={200} value={selectedBlock.title ?? ''} onChange={event => updateBlock(selectedBlock.id, { title: event.target.value || null })} placeholder="Add a heading" /></label>
                        {selectedBlock.type !== 'menu' && <label className={labelClass}>Supporting text<textarea className={`${inputClass} resize-y`} rows={4} maxLength={2000} value={selectedBlock.text ?? ''} onChange={event => updateBlock(selectedBlock.id, { text: event.target.value || null })} placeholder="Write a short message for customers" /><span className="mt-1 block text-right font-normal text-gray-500">{selectedBlock.text?.length ?? 0}/2000</span></label>}
                        {(selectedBlock.type === 'image' || selectedBlock.type === 'hero') && <label className={labelClass}>Image URL<input className={inputClass} maxLength={500} type="url" value={selectedBlock.imageUrl ?? ''} onChange={event => updateBlock(selectedBlock.id, { imageUrl: event.target.value || null })} placeholder="https://… or uploaded image path" /><span className="mt-1 block font-normal text-gray-500">Use an HTTPS link or an image already uploaded to your store.</span></label>}
                        {(selectedBlock.type === 'hero' || selectedBlock.type === 'cta') && <>
                          <label className={labelClass}>Button label<input className={inputClass} maxLength={80} value={selectedBlock.buttonLabel ?? ''} onChange={event => updateBlock(selectedBlock.id, { buttonLabel: event.target.value || null })} placeholder="Browse the menu" /></label>
                          <label className={labelClass}>Button link<input className={inputClass} maxLength={500} value={selectedBlock.buttonUrl ?? ''} onChange={event => updateBlock(selectedBlock.id, { buttonUrl: event.target.value || null })} placeholder="#menu or /orders" /><span className="mt-1 block font-normal text-gray-500">Use a page path, an anchor such as #menu, or an HTTPS link.</span></label>
                        </>}
                        {['menu', 'rooms', 'tour-packages', 'storefronts'].includes(selectedBlock.type) && <>
                          <label className={labelClass}>{selectedBlock.type === 'menu' ? 'Menu category' : selectedBlock.type === 'rooms' ? 'Room type' : selectedBlock.type === 'tour-packages' ? 'Tour category' : 'Marketplace category'} <span className="font-normal text-gray-500">(optional)</span><input className={inputClass} maxLength={100} value={selectedBlock.productCategory ?? ''} onChange={event => updateBlock(selectedBlock.id, { productCategory: event.target.value || null })} placeholder="Show all" /></label>
                          <div className="grid grid-cols-2 gap-3">
                            <label className={labelClass}>Arrangement<select className={inputClass} value={selectedBlock.contentLayout ?? 'grid'} onChange={event => updateBlock(selectedBlock.id, { contentLayout: event.target.value as StorefrontPageBlock['contentLayout'] })}><option value="grid">Product grid</option><option value="list">Compact list</option><option value="featured">Featured item</option><option value="carousel">Horizontal carousel</option></select></label>
                            <label className={labelClass}>Columns<select className={inputClass} value={selectedBlock.columns ?? 3} onChange={event => updateBlock(selectedBlock.id, { columns: Number(event.target.value) })}><option value={2}>2 columns</option><option value={3}>3 columns</option><option value={4}>4 columns</option></select></label>
                          </div>
                          <label className={labelClass}>Card hover effect<select className={inputClass} value={selectedBlock.hoverEffect ?? 'lift'} onChange={event => updateBlock(selectedBlock.id, { hoverEffect: event.target.value as StorefrontPageBlock['hoverEffect'] })}><option value="none">None</option><option value="lift">Lift with shadow</option><option value="scale">Scale</option><option value="glow">Brand glow</option><option value="reveal">Reveal details</option></select></label>
                        </>}
                        <div className="grid grid-cols-2 gap-3 border-t border-gray-200 pt-4">
                          <label className={labelClass}>Background<input className={`${inputClass} h-10 p-1`} type="color" value={selectedBlock.backgroundColor || '#ffffff'} onChange={event => updateBlock(selectedBlock.id, { backgroundColor: event.target.value })} /></label>
                          <label className={labelClass}>Text colour<input className={`${inputClass} h-10 p-1`} type="color" value={selectedBlock.textColor || '#111827'} onChange={event => updateBlock(selectedBlock.id, { textColor: event.target.value })} /></label>
                          <label className={labelClass}>Text alignment<select className={inputClass} value={selectedBlock.alignment ?? 'left'} onChange={event => updateBlock(selectedBlock.id, { alignment: event.target.value as StorefrontPageBlock['alignment'] })}><option value="left">Left</option><option value="center">Center</option><option value="right">Right</option></select></label>
                          <label className={labelClass}>Corner radius<input className={inputClass} type="number" min={0} max={48} value={selectedBlock.borderRadius ?? 16} onChange={event => updateBlock(selectedBlock.id, { borderRadius: Math.min(48, Math.max(0, Number(event.target.value) || 0)) })} /></label>
                        </div>

                        <div className="border-t border-gray-200 pt-4">
                          <button type="button" aria-expanded={showLayout} onClick={() => setShowLayout(open => !open)} className="flex w-full items-center justify-between text-left text-xs font-semibold text-gray-700">
                            Responsive position and size <span aria-hidden="true" className="text-gray-400">{showLayout ? '−' : '+'}</span>
                          </button>
                          {showLayout && <div className="mt-3 grid grid-cols-2 gap-3">
                            {([
                              ['column', 'Start column', 0, Math.max(0, 12 - selectedBlock.columnSpan)],
                              ['row', 'Start row', 0, Math.max(0, 20 - selectedBlock.rowSpan)],
                              ['columnSpan', 'Width', 1, 12 - selectedBlock.column],
                              ['rowSpan', 'Height', 1, 20 - selectedBlock.row],
                            ] as const).map(([field, caption, min, max]) => (
                              <label key={field} className={labelClass}>{caption}<input className={inputClass} type="number" min={min} max={max} value={selectedBlock[field]} onChange={event => {
                                const parsed = Number(event.target.value);
                                const next = Number.isFinite(parsed) ? Math.min(max, Math.max(min, parsed)) : min;
                                updateBlock(selectedBlock.id, { [field]: next });
                              }} /></label>
                            ))}
                          </div>}
                        </div>
                      </div>
                    </>
                  ) : (
                    <div className="rounded-xl border border-dashed border-gray-300 bg-white p-5 text-center">
                      <MousePointer2 className="mx-auto text-gray-400" size={20} aria-hidden="true" />
                      <p className="mt-2 text-sm font-semibold text-gray-800">Choose a block</p>
                      <p className="mt-1 text-xs text-gray-500">Select a preview block or add one to this section.</p>
                    </div>
                  )}
                </aside>
              </div>
            </>
          ) : (
            <div className="p-8 text-center">
              <p className="text-sm font-semibold text-gray-900">Your page has no sections yet</p>
              <p className="mt-1 text-sm text-gray-500">Add a section to start creating your storefront page.</p>
            </div>
          )}
        </div>
      </div>
      <div className="flex items-center gap-2 border-t border-gray-200 bg-gray-50 px-5 py-3 text-xs text-gray-500 sm:px-6">
        <ArrowRight size={14} aria-hidden="true" />
        <span>Changes are part of Storefront settings. Save settings below to publish them.</span>
      </div>
    </section>
  );
}
