# Day 1 README

## Why do plug-ins enforce rules for every caller, but client scripts don't?
A client script lives on the form, so it only runs when someone uses that screen. A plug-in lives inside Dataverse so every request must go through it, whether it comes from a form, a flow, the Web API or an app. For a rule like "P1 needs an Asset," that is the only way to make it true everywhere.

## When are elastic or virtual tables correct, and what do they give up?
Elastic tables are correct when there is a huge amount of fast-arriving data, like 50 million sensor readings a year. They give up rollups, business rules and many-to-many relationships. Virtual tables are correct when the data must stay in another system but you want it to look like a Dataverse table. They give up row security and auditing.
