with source as (
    select * from {{ source('nba', 'teams') }}
),
renamed as (
    select
        ---------- ids
        natural_key as team_id,
        ---------- strings
        raw_data:full_name::string as team_name,
        raw_data:abbreviation::string as team_abbreviation,
        raw_data:nickname::string as team_nickname,
        raw_data:city::string as team_city,
        raw_data:state::string as team_state,
        ---------- numerics
        raw_data:year_founded::int as founded_year,
        ---------- lineage
        extracted_at::timestamp_ntz as extracted_at,
        source_method
    from source
)
select * from renamed
