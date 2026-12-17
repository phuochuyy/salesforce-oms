import { LightningElement, api } from 'lwc';
import { CloseActionScreenEvent } from 'lightning/actions';
import { ShowToastEvent } from 'lightning/platformShowToastEvent';
import { notifyRecordUpdateAvailable } from 'lightning/uiRecordApi';
import getCancelInfo from '@salesforce/apex/OrderCancelController.getCancelInfo';
import cancelOrder from '@salesforce/apex/OrderCancelController.cancelOrder';

export default class CancelOrder extends LightningElement {
    info;
    reason = '';
    isBusy = false;
    errorMessage = '';
    orderId;

    /** Set by the platform after the component is created, so loading starts here. */
    @api
    get recordId() {
        return this.orderId;
    }
    set recordId(value) {
        if (value && value !== this.orderId) {
            this.orderId = value;
            this.load();
        }
    }

    get hasReceivedMoney() {
        return this.info.paidAmount > 0;
    }

    get isRefundBlocked() {
        return this.hasReceivedMoney && !this.info.canRefund;
    }

    get showForm() {
        return Boolean(this.info) && this.info.canCancel && !this.isRefundBlocked;
    }

    get showRefundBlocked() {
        return Boolean(this.info) && this.info.canCancel && this.isRefundBlocked;
    }

    get showNotAllowed() {
        return Boolean(this.info) && !this.info.canCancel;
    }

    get submitLabel() {
        return this.hasReceivedMoney ? 'Refund and Cancel Order' : 'Cancel Order';
    }

    get isSubmitDisabled() {
        return this.isBusy || !this.reason.trim();
    }

    async load() {
        await this.run(async () => {
            this.info = await getCancelInfo({ orderId: this.orderId });
        });
    }

    handleReasonChange(event) {
        this.reason = event.detail.value;
    }

    async handleSubmit() {
        if (this.isSubmitDisabled) {
            return;
        }
        await this.run(async () => {
            await cancelOrder({
                orderId: this.orderId,
                reason: this.reason,
                refundAmount: this.info.paidAmount
            });
            notifyRecordUpdateAvailable([{ recordId: this.orderId }]);
            this.dispatchEvent(
                new ShowToastEvent({ title: `Order ${this.info.orderNumber} cancelled`, variant: 'success' })
            );
            this.handleClose();
        });
    }

    handleClose() {
        this.dispatchEvent(new CloseActionScreenEvent());
    }

    async run(action) {
        this.isBusy = true;
        this.errorMessage = '';
        try {
            await action();
        } catch (error) {
            const message = error?.body?.message ?? error?.message ?? 'Unknown error';
            this.errorMessage = message.replace(/\[OMS-[A-Z]+\d+\]\s*/g, '');
        } finally {
            this.isBusy = false;
        }
    }
}
