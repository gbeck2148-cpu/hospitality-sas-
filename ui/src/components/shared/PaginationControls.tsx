import { ChevronLeft, ChevronRight, ChevronsLeft, ChevronsRight } from 'lucide-react';

export function PaginationControls({
  page,
  pageSize,
  total,
  onPageChange,
  onPageSizeChange,
  pageSizeOptions = [10, 25, 50],
}: {
  page: number;
  pageSize: number;
  total: number;
  onPageChange: (page: number) => void;
  onPageSizeChange?: (pageSize: number) => void;
  pageSizeOptions?: number[];
}) {
  const pageCount = Math.max(1, Math.ceil(total / pageSize));
  const currentPage = Math.min(page, pageCount);
  const first = total === 0 ? 0 : (currentPage - 1) * pageSize + 1;
  const last = Math.min(currentPage * pageSize, total);
  const disabled = (target: number) => target < 1 || target > pageCount || target === currentPage;

  return (
    <nav aria-label="Pagination" className="flex flex-wrap items-center justify-between gap-3 border-t border-gray-100 px-3 py-3 text-sm">
      <p className="text-gray-600">Showing {first}–{last} of {total}</p>
      <div className="flex flex-wrap items-center gap-2">
        {onPageSizeChange && <label className="flex items-center gap-2 text-xs text-gray-600">
          Rows
          <select aria-label="Rows per page" className="rounded-md border border-gray-300 bg-white px-2 py-1.5 text-sm"
            value={pageSize} onChange={event => onPageSizeChange(Number(event.target.value))}>
            {pageSizeOptions.map(size => <option key={size} value={size}>{size}</option>)}
          </select>
        </label>}
        <div className="flex items-center gap-1">
          <button type="button" aria-label="First page" className="btn-ghost p-2" disabled={disabled(1)} onClick={() => onPageChange(1)}><ChevronsLeft size={16} /></button>
          <button type="button" aria-label="Previous page" className="btn-ghost p-2" disabled={disabled(currentPage - 1)} onClick={() => onPageChange(currentPage - 1)}><ChevronLeft size={16} /></button>
          <span className="min-w-16 text-center text-xs text-gray-600">{currentPage} / {pageCount}</span>
          <button type="button" aria-label="Next page" className="btn-ghost p-2" disabled={disabled(currentPage + 1)} onClick={() => onPageChange(currentPage + 1)}><ChevronRight size={16} /></button>
          <button type="button" aria-label="Last page" className="btn-ghost p-2" disabled={disabled(pageCount)} onClick={() => onPageChange(pageCount)}><ChevronsRight size={16} /></button>
        </div>
      </div>
    </nav>
  );
}
