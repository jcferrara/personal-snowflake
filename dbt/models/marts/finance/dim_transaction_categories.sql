{{ config(materialized = 'table') }}

with

{{
    import_models(
        refs = [ref('transaction_categories')],
        ctes = ['transaction_categories']
    )
}},

/* The category list, with a display name that is never null. */
categories_with_names as (

    select
        ---------- ids
        category_id,
        ---------- strings
        transaction_type,
        category,
        sub_category,
        category || coalesce(' > ' || sub_category, '') as category_full_name,
        category_description,
        ---------- numerics
        sort_order,
        ---------- booleans
        is_active
    from transaction_categories

)

select * from categories_with_names
