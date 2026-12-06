ALTER TABLE public.orders
    ADD CONSTRAINT ck_orders_dine_in_table_required
    CHECK (fulfillment_type != 'DineIn' OR dining_table_id IS NOT NULL);
