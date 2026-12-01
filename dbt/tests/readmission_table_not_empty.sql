-- Python gate: "readmission table is empty". Returns one row (a failure) when the table has no rows.
SELECT count(*) AS n FROM {{ ref('gold_readmission_30d') }} HAVING count(*) = 0
