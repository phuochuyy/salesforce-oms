const lwcConfig = require('@salesforce/eslint-config-lwc');
const jestPlugin = require('eslint-plugin-jest');

const LWC = 'force-app/**/lwc/**/*.js';
const LWC_TESTS = 'force-app/**/lwc/**/__tests__/**/*.js';

module.exports = [
    ...lwcConfig.configs.recommended.map((config) => ({ ...config, files: [LWC] })),
    { ...jestPlugin.configs['flat/recommended'], files: [LWC_TESTS] },
    {
        // Tests run in Node, not in Lightning: component-only restrictions do not apply.
        files: [LWC_TESTS],
        languageOptions: { globals: { require: 'readonly' } },
        rules: {
            '@lwc/lwc/no-async-operation': 'off',
            '@lwc/lwc/no-inner-html': 'off'
        }
    }
];
