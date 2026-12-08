import { fireEvent, render, screen } from '@testing-library/react';
import { describe, expect, it } from 'vitest';
import { DialogProvider, promptAction } from './shared';

describe('shared prompt dialog', () => {
  it('exposes the context-specific input label to assistive technology', async () => {
    render(
      <DialogProvider>
        <button
          type="button"
          onClick={() => void promptAction('Enter the customer order total.', {
            inputLabel: 'Order total',
            title: 'Record points earned',
          })}
        >
          Open prompt
        </button>
      </DialogProvider>,
    );

    fireEvent.click(screen.getByRole('button', { name: 'Open prompt' }));

    expect(await screen.findByRole('textbox', { name: 'Order total' })).toBeTruthy();

    fireEvent.click(screen.getByRole('button', { name: 'Close dialog' }));
  });
});
