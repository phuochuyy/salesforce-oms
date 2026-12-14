# Order of Execution – debug log excerpt (oms-dev, anonymous Apex inside a savepoint, rolled back)

Flow 01IgL000009bcut = OMS_Order_Set_Draft_Expiry. Filtered to CODE_UNIT and USER_DEBUG lines.

```
CODE_UNIT_STARTED|[EXTERNAL]|execute_anonymous_apex
USER_DEBUG|[4]|ERROR|OOE|STEP 1 insert order (before-save Flow sets Draft Expiry)
CODE_UNIT_STARTED|[EXTERNAL]|Flow:01IgL000009bcut
CODE_UNIT_STARTED|[EXTERNAL]|01qgL000007lpow|OrderTrigger on Order trigger event BeforeInsert|__sfdc_trigger/OrderTrigger
CODE_UNIT_STARTED|[EXTERNAL]|Validation:Order:new
CODE_UNIT_STARTED|[EXTERNAL]|Workflow:01IgL000009bcut
CODE_UNIT_STARTED|[EXTERNAL]|Flow:01IgL000009bcut
CODE_UNIT_STARTED|[EXTERNAL]|Flow:01IgL000009bcut
CODE_UNIT_STARTED|[EXTERNAL]|Validation:Order_Item:new
CODE_UNIT_STARTED|[EXTERNAL]|Flow:01IgL000009bcut
CODE_UNIT_STARTED|[EXTERNAL]|01qgL000007lpow|OrderTrigger on Order trigger event BeforeUpdate|__sfdc_trigger/OrderTrigger
CODE_UNIT_STARTED|[EXTERNAL]|Validation:Order:a02gL00000eC3fp
CODE_UNIT_STARTED|[EXTERNAL]|01qgL000007lpow|OrderTrigger on Order trigger event AfterUpdate|__sfdc_trigger/OrderTrigger
CODE_UNIT_STARTED|[EXTERNAL]|Workflow:01IgL000009bcut
CODE_UNIT_STARTED|[EXTERNAL]|Flow:01IgL000009bcut
CODE_UNIT_STARTED|[EXTERNAL]|Flow:01IgL000009bcut
USER_DEBUG|[8]|ERROR|OOE|STEP 2 confirm high-value order without approval (trigger reserves, then VR04 fails)
CODE_UNIT_STARTED|[EXTERNAL]|Flow:01IgL000009bcut
CODE_UNIT_STARTED|[EXTERNAL]|01qgL000007lpow|OrderTrigger on Order trigger event BeforeUpdate|__sfdc_trigger/OrderTrigger
CODE_UNIT_STARTED|[EXTERNAL]|Validation:Order:a02gL00000eC3fp
USER_DEBUG|[11]|ERROR|OOE|STEP 2 result success=false error=[OMS-VR04] Orders above 50,000,000 must be approved by a Manager before they can be confirmed.
```
