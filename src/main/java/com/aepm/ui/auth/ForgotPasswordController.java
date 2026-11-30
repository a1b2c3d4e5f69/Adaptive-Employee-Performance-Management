package com.aepm.ui.auth;

import com.aepm.logic.auth.AuthService;

import com.aepm.ui.components.UIHelper;
import com.aepm.ui.navigation.NavigationManager;

import javafx.concurrent.Task;

import javafx.fxml.FXML;

import javafx.geometry.Insets;
import javafx.geometry.Pos;

import javafx.scene.control.Button;
import javafx.scene.control.Dialog;
import javafx.scene.control.DialogPane;
import javafx.scene.control.Label;
import javafx.scene.control.PasswordField;
import javafx.scene.control.ProgressIndicator;
import javafx.scene.control.TextField;

import javafx.scene.layout.HBox;
import javafx.scene.layout.Priority;
import javafx.scene.layout.Region;
import javafx.scene.layout.StackPane;
import javafx.scene.layout.VBox;

import javafx.scene.paint.Color;
import javafx.scene.shape.Circle;

import javafx.stage.Stage;

public class ForgotPasswordController {

    @FXML
    private TextField emailField;

    @FXML
    private TextField codeField;

    @FXML
    private PasswordField newPasswordField;

    @FXML
    private TextField newPasswordVisibleField;

    @FXML
    private Button newPasswordEyeButton;

    @FXML
    private PasswordField confirmPasswordField;

    @FXML
    private TextField confirmPasswordVisibleField;

    @FXML
    private Button confirmPasswordEyeButton;

    @FXML
    private Button sendCodeButton;

    @FXML
    private Button resetButton;

    @FXML
    private ProgressIndicator loadingIndicator;

    @FXML
    private Label messageLabel;

    @FXML
    private VBox resetSection;


    private final AuthService authService =
            new AuthService();


    private boolean newPasswordVisible;

    private boolean confirmPasswordVisible;


    // =========================================================
    // INITIALIZE
    // =========================================================

    @FXML
    public void initialize() {

        UIHelper.hideMessage(
                messageLabel
        );


        loadingIndicator.setVisible(
                false
        );


        loadingIndicator.setManaged(
                false
        );


        resetSection.setVisible(
                false
        );


        resetSection.setManaged(
                false
        );


        newPasswordVisible =
                false;


        confirmPasswordVisible =
                false;
    }


    // =========================================================
    // SEND RECOVERY CODE
    // =========================================================

    @FXML
    private void handleSendCode() {

        String email =
                emailField
                        .getText()
                        .trim();


        String validation =
                authService
                        .validateRecoveryEmail(
                                email
                        );


        if (validation != null) {

            UIHelper.showError(
                    messageLabel,
                    validation
            );


            showProfessionalErrorPopup(
                    "Unable to Send Recovery Code",
                    "Invalid email address",
                    validation,
                    "Enter the email address registered with your AEPM account."
            );


            return;
        }


        UIHelper.hideMessage(
                messageLabel
        );


        setLoading(
                true
        );


        Task<Void> task =
                new Task<>() {

                    @Override
                    protected Void call()
                            throws Exception {

                        authService
                                .requestPasswordReset(
                                        email
                                );


                        return null;
                    }
                };


        // =====================================================
        // SUCCESS
        // =====================================================

        task.setOnSucceeded(
                event -> {

                    setLoading(
                            false
                    );


                    resetSection.setVisible(
                            true
                    );


                    resetSection.setManaged(
                            true
                    );


                    emailField.setDisable(
                            true
                    );


                    UIHelper.showSuccess(
                            messageLabel,
                            "Recovery code sent. Check your email."
                    );


                    showProfessionalSuccessPopup(
                            "Recovery Code Sent",
                            "Check your email",
                            "A password recovery code has been sent to your email address.\n\n"
                                    + "Enter the recovery code below together with your new password.",
                            "Continue",
                            null
                    );
                }
        );


        // =====================================================
        // FAILED
        // =====================================================

        task.setOnFailed(
                event -> {

                    setLoading(
                            false
                    );


                    Throwable error =
                            task.getException();


                    if (error != null) {

                        error.printStackTrace();
                    }


                    String message =
                            error == null
                                    || error.getMessage() == null
                                    || error
                                    .getMessage()
                                    .isBlank()

                                    ? "Unable to send the recovery code."

                                    : error.getMessage();


                    UIHelper.showError(
                            messageLabel,
                            message
                    );


                    showProfessionalErrorPopup(
                            "Unable to Send Recovery Code",
                            "Recovery email could not be sent",
                            message,
                            "Check your internet connection and verify the email address. "
                                    + "If you recently requested another recovery code, wait a moment before trying again."
                    );
                }
        );


        Thread thread =
                new Thread(
                        task,
                        "password-recovery-request"
                );


        thread.setDaemon(
                true
        );


        thread.start();
    }


    // =========================================================
    // RESET PASSWORD
    // =========================================================

    @FXML
    private void handleResetPassword() {

        String email =
                emailField
                        .getText()
                        .trim();


        String code =
                codeField
                        .getText()
                        .trim();


        String newPassword =
                getNewPassword();


        String confirmPassword =
                getConfirmPassword();


        String validation =
                authService
                        .validatePasswordReset(
                                email,
                                code,
                                newPassword,
                                confirmPassword
                        );


        if (validation != null) {

            UIHelper.showError(
                    messageLabel,
                    validation
            );


            showProfessionalErrorPopup(
                    "Password Reset Failed",
                    "Please check your information",
                    validation,
                    getResetValidationSuggestion(
                            validation
                    )
            );


            return;
        }


        UIHelper.hideMessage(
                messageLabel
        );


        setLoading(
                true
        );


        Task<Void> task =
                new Task<>() {

                    @Override
                    protected Void call()
                            throws Exception {

                        authService
                                .resetPasswordWithRecoveryCode(
                                        email,
                                        code,
                                        newPassword
                                );


                        return null;
                    }
                };


        // =====================================================
        // SUCCESS
        // =====================================================

        task.setOnSucceeded(
                event -> {

                    setLoading(
                            false
                    );


                    UIHelper.hideMessage(
                            messageLabel
                    );


                    showProfessionalSuccessPopup(
                            "Password Reset Successful",
                            "Password updated successfully",
                            "Your AEPM account password has been updated.\n\n"
                                    + "You can now sign in using your new password.",
                            "Go to Sign In",
                            this::goToLogin
                    );
                }
        );


        // =====================================================
        // FAILED
        // =====================================================

        task.setOnFailed(
                event -> {

                    setLoading(
                            false
                    );


                    Throwable error =
                            task.getException();


                    if (error != null) {

                        error.printStackTrace();
                    }


                    String message =
                            error == null
                                    || error.getMessage() == null
                                    || error
                                    .getMessage()
                                    .isBlank()

                                    ? "Unable to reset your password."

                                    : error.getMessage();


                    UIHelper.showError(
                            messageLabel,
                            message
                    );


                    showProfessionalErrorPopup(
                            "Password Reset Failed",
                            "Unable to reset your password",
                            message,
                            getResetErrorSuggestion(
                                    message
                            )
                    );
                }
        );


        Thread thread =
                new Thread(
                        task,
                        "password-reset-task"
                );


        thread.setDaemon(
                true
        );


        thread.start();
    }


    // =========================================================
    // PROFESSIONAL SUCCESS POPUP
    // =========================================================

    private void showProfessionalSuccessPopup(
            String title,
            String heading,
            String message,
            String buttonText,
            Runnable action
    ) {

        Dialog<Void> dialog =
                new Dialog<>();


        dialog.setTitle(
                title
        );


        DialogPane pane =
                dialog.getDialogPane();


        pane.setPrefWidth(
                470
        );


        pane.setMinWidth(
                470
        );


        pane.setStyle(
                "-fx-background-color: #FFFFFF;"
                        + "-fx-font-family: 'Plus Jakarta Sans';"
                        + "-fx-background-radius: 16;"
        );


        pane.getButtonTypes()
                .clear();


        // =====================================================
        // ICON
        // =====================================================

        Circle iconCircle =
                new Circle(
                        27
                );


        iconCircle.setFill(
                Color.web(
                        "#DCFCE7"
                )
        );


        Label icon =
                new Label(
                        "✓"
                );


        icon.setStyle(
                "-fx-text-fill: #16A34A;"
                        + "-fx-font-size: 24px;"
                        + "-fx-font-weight: 800;"
        );


        StackPane iconContainer =
                new StackPane(
                        iconCircle,
                        icon
                );


        iconContainer.setMinSize(
                54,
                54
        );


        iconContainer.setMaxSize(
                54,
                54
        );


        // =====================================================
        // HEADING
        // =====================================================

        Label headingLabel =
                new Label(
                        heading
                );


        headingLabel.setWrapText(
                true
        );


        headingLabel.setStyle(
                "-fx-font-size: 20px;"
                        + "-fx-font-weight: 800;"
                        + "-fx-text-fill: #10264A;"
        );


        Label messageText =
                new Label(
                        message
                );


        messageText.setWrapText(
                true
        );


        messageText.setMaxWidth(
                340
        );


        messageText.setStyle(
                "-fx-font-size: 13px;"
                        + "-fx-text-fill: #64748B;"
                        + "-fx-line-spacing: 3px;"
        );


        VBox textBox =
                new VBox(
                        7,
                        headingLabel,
                        messageText
                );


        textBox.setMaxWidth(
                Double.MAX_VALUE
        );


        HBox.setHgrow(
                textBox,
                Priority.ALWAYS
        );


        // =====================================================
        // HEADER ROW
        // =====================================================

        HBox header =
                new HBox(
                        16,
                        iconContainer,
                        textBox
                );


        header.setAlignment(
                Pos.CENTER_LEFT
        );


        // =====================================================
        // DIVIDER
        // =====================================================

        Region divider =
                new Region();


        divider.setPrefHeight(
                1
        );


        divider.setStyle(
                "-fx-background-color: #E2E8F0;"
        );


        // =====================================================
        // ACTION BUTTON
        // =====================================================

        Button actionButton =
                new Button(
                        buttonText
                );


        actionButton.setPrefHeight(
                42
        );


        actionButton.setMinWidth(
                130
        );


        actionButton.setStyle(
                "-fx-background-color: #2563EB;"
                        + "-fx-text-fill: #FFFFFF;"
                        + "-fx-font-size: 13px;"
                        + "-fx-font-weight: 700;"
                        + "-fx-background-radius: 9;"
                        + "-fx-cursor: hand;"
                        + "-fx-padding: 10 22;"
        );


        actionButton.setOnAction(
                event -> {

                    dialog.close();


                    if (action != null) {

                        action.run();
                    }
                }
        );


        Region spacer =
                new Region();


        HBox.setHgrow(
                spacer,
                Priority.ALWAYS
        );


        HBox footer =
                new HBox(
                        spacer,
                        actionButton
                );


        footer.setAlignment(
                Pos.CENTER_RIGHT
        );


        // =====================================================
        // CONTENT
        // =====================================================

        VBox content =
                new VBox(
                        22,
                        header,
                        divider,
                        footer
                );


        content.setPadding(
                new Insets(
                        28
                )
        );


        content.setStyle(
                "-fx-background-color: #FFFFFF;"
                        + "-fx-background-radius: 16;"
        );


        pane.setContent(
                content
        );


        dialog.setResizable(
                false
        );


        dialog.showAndWait();
    }


    // =========================================================
    // PROFESSIONAL ERROR POPUP
    // =========================================================

    private void showProfessionalErrorPopup(
            String title,
            String heading,
            String message,
            String suggestion
    ) {

        Dialog<Void> dialog =
                new Dialog<>();


        dialog.setTitle(
                title
        );


        DialogPane pane =
                dialog.getDialogPane();


        pane.setPrefWidth(
                490
        );


        pane.setMinWidth(
                490
        );


        pane.setStyle(
                "-fx-background-color: #FFFFFF;"
                        + "-fx-font-family: 'Plus Jakarta Sans';"
                        + "-fx-background-radius: 16;"
        );


        pane.getButtonTypes()
                .clear();


        // =====================================================
        // ERROR ICON
        // =====================================================

        Circle iconCircle =
                new Circle(
                        27
                );


        iconCircle.setFill(
                Color.web(
                        "#FEE2E2"
                )
        );


        Label icon =
                new Label(
                        "!"
                );


        icon.setStyle(
                "-fx-text-fill: #DC2626;"
                        + "-fx-font-size: 23px;"
                        + "-fx-font-weight: 800;"
        );


        StackPane iconContainer =
                new StackPane(
                        iconCircle,
                        icon
                );


        iconContainer.setMinSize(
                54,
                54
        );


        iconContainer.setMaxSize(
                54,
                54
        );


        // =====================================================
        // ERROR TEXT
        // =====================================================

        Label headingLabel =
                new Label(
                        heading
                );


        headingLabel.setWrapText(
                true
        );


        headingLabel.setStyle(
                "-fx-font-size: 20px;"
                        + "-fx-font-weight: 800;"
                        + "-fx-text-fill: #10264A;"
        );


        Label messageText =
                new Label(
                        message
                );


        messageText.setWrapText(
                true
        );


        messageText.setMaxWidth(
                350
        );


        messageText.setStyle(
                "-fx-font-size: 13px;"
                        + "-fx-text-fill: #64748B;"
        );


        VBox textBox =
                new VBox(
                        7,
                        headingLabel,
                        messageText
                );


        textBox.setMaxWidth(
                Double.MAX_VALUE
        );


        HBox.setHgrow(
                textBox,
                Priority.ALWAYS
        );


        HBox header =
                new HBox(
                        16,
                        iconContainer,
                        textBox
                );


        header.setAlignment(
                Pos.CENTER_LEFT
        );


        // =====================================================
        // SUGGESTION CARD
        // =====================================================

        Label suggestionTitle =
                new Label(
                        "Suggestion"
                );


        suggestionTitle.setStyle(
                "-fx-font-size: 12px;"
                        + "-fx-font-weight: 800;"
                        + "-fx-text-fill: #92400E;"
        );


        Label suggestionText =
                new Label(
                        suggestion
                );


        suggestionText.setWrapText(
                true
        );


        suggestionText.setStyle(
                "-fx-font-size: 12px;"
                        + "-fx-text-fill: #78350F;"
                        + "-fx-line-spacing: 2px;"
        );


        VBox suggestionCard =
                new VBox(
                        6,
                        suggestionTitle,
                        suggestionText
                );


        suggestionCard.setPadding(
                new Insets(
                        13
                )
        );


        suggestionCard.setStyle(
                "-fx-background-color: #FFF7ED;"
                        + "-fx-background-radius: 10;"
                        + "-fx-border-color: #FED7AA;"
                        + "-fx-border-radius: 10;"
        );


        // =====================================================
        // DIVIDER
        // =====================================================

        Region divider =
                new Region();


        divider.setPrefHeight(
                1
        );


        divider.setStyle(
                "-fx-background-color: #E2E8F0;"
        );


        // =====================================================
        // OK BUTTON
        // =====================================================

        Button okButton =
                new Button(
                        "OK"
                );


        okButton.setPrefHeight(
                42
        );


        okButton.setMinWidth(
                100
        );


        okButton.setStyle(
                "-fx-background-color: #2563EB;"
                        + "-fx-text-fill: #FFFFFF;"
                        + "-fx-font-size: 13px;"
                        + "-fx-font-weight: 700;"
                        + "-fx-background-radius: 9;"
                        + "-fx-cursor: hand;"
                        + "-fx-padding: 10 22;"
        );


        okButton.setOnAction(
                event ->
                        dialog.close()
        );


        Region spacer =
                new Region();


        HBox.setHgrow(
                spacer,
                Priority.ALWAYS
        );


        HBox footer =
                new HBox(
                        spacer,
                        okButton
                );


        footer.setAlignment(
                Pos.CENTER_RIGHT
        );


        // =====================================================
        // CONTENT
        // =====================================================

        VBox content =
                new VBox(
                        18,
                        header,
                        suggestionCard,
                        divider,
                        footer
                );


        content.setPadding(
                new Insets(
                        28
                )
        );


        content.setStyle(
                "-fx-background-color: #FFFFFF;"
                        + "-fx-background-radius: 16;"
        );


        pane.setContent(
                content
        );


        dialog.setResizable(
                false
        );


        dialog.showAndWait();
    }


    // =========================================================
    // PASSWORD VISIBILITY
    // =========================================================

    @FXML
    private void toggleNewPasswordVisibility() {

        newPasswordVisible =
                togglePassword(
                        newPasswordField,
                        newPasswordVisibleField,
                        newPasswordEyeButton,
                        newPasswordVisible
                );
    }


    @FXML
    private void toggleConfirmPasswordVisibility() {

        confirmPasswordVisible =
                togglePassword(
                        confirmPasswordField,
                        confirmPasswordVisibleField,
                        confirmPasswordEyeButton,
                        confirmPasswordVisible
                );
    }


    private boolean togglePassword(
            PasswordField hiddenField,
            TextField visibleField,
            Button eyeButton,
            boolean currentlyVisible
    ) {

        if (currentlyVisible) {

            hiddenField.setText(
                    visibleField.getText()
            );


            hiddenField.setVisible(
                    true
            );


            hiddenField.setManaged(
                    true
            );


            visibleField.setVisible(
                    false
            );


            visibleField.setManaged(
                    false
            );


            eyeButton.setText(
                    "👁"
            );


            hiddenField.requestFocus();


            hiddenField.positionCaret(
                    hiddenField
                            .getText()
                            .length()
            );


            return false;
        }


        visibleField.setText(
                hiddenField.getText()
        );


        visibleField.setVisible(
                true
        );


        visibleField.setManaged(
                true
        );


        hiddenField.setVisible(
                false
        );


        hiddenField.setManaged(
                false
        );


        eyeButton.setText(
                "🙈"
        );


        visibleField.requestFocus();


        visibleField.positionCaret(
                visibleField
                        .getText()
                        .length()
        );


        return true;
    }


    private String getNewPassword() {

        return newPasswordVisible
                ? newPasswordVisibleField.getText()
                : newPasswordField.getText();
    }


    private String getConfirmPassword() {

        return confirmPasswordVisible
                ? confirmPasswordVisibleField.getText()
                : confirmPasswordField.getText();
    }


    // =========================================================
    // RESET VALIDATION SUGGESTIONS
    // =========================================================

    private String getResetValidationSuggestion(
            String message
    ) {

        String lower =
                message == null
                        ? ""
                        : message.toLowerCase();


        if (
                lower.contains(
                        "recovery code"
                )
        ) {

            return "Enter the recovery code that was sent to your registered email address.";
        }


        if (
                lower.contains(
                        "match"
                )
        ) {

            return "Make sure New Password and Confirm New Password contain exactly the same value.";
        }


        if (
                lower.contains(
                        "6 characters"
                )
        ) {

            return "Use a password containing at least 6 characters.";
        }


        if (
                lower.contains(
                        "email"
                )
        ) {

            return "Enter the registered email address used to request the recovery code.";
        }


        return "Check all fields and try again.";
    }


    private String getResetErrorSuggestion(
            String message
    ) {

        String lower =
                message == null
                        ? ""
                        : message.toLowerCase();


        if (
                lower.contains(
                        "expired"
                )
                        || lower.contains(
                        "invalid"
                )
                        || lower.contains(
                        "token"
                )
        ) {

            return "The recovery code may be invalid or expired. Request a new recovery code and try again.";
        }


        return "Check your recovery code and internet connection. "
                + "If the problem continues, request a new recovery code.";
    }


    // =========================================================
    // LOADING
    // =========================================================

    private void setLoading(
            boolean loading
    ) {

        sendCodeButton.setDisable(
                loading
        );


        resetButton.setDisable(
                loading
        );


        codeField.setDisable(
                loading
        );


        newPasswordField.setDisable(
                loading
        );


        newPasswordVisibleField.setDisable(
                loading
        );


        confirmPasswordField.setDisable(
                loading
        );


        confirmPasswordVisibleField.setDisable(
                loading
        );


        newPasswordEyeButton.setDisable(
                loading
        );


        confirmPasswordEyeButton.setDisable(
                loading
        );


        loadingIndicator.setVisible(
                loading
        );


        loadingIndicator.setManaged(
                loading
        );
    }


    // =========================================================
    // BACK TO LOGIN
    // =========================================================

    @FXML
    private void goToLogin() {

        Stage stage =
                (Stage) sendCodeButton
                        .getScene()
                        .getWindow();


        NavigationManager.navigate(
                stage,
                "/fxml/auth/login.fxml"
        );
    }
}