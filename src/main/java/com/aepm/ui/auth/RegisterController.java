package com.aepm.ui.auth;

import com.aepm.logic.auth.RegisterService;

import com.aepm.ui.components.UIHelper;
import com.aepm.ui.navigation.NavigationManager;

import javafx.concurrent.Task;
import javafx.fxml.FXML;

import javafx.scene.control.Alert;
import javafx.scene.control.Button;
import javafx.scene.control.ButtonBar;
import javafx.scene.control.ButtonType;
import javafx.scene.control.Label;
import javafx.scene.control.PasswordField;
import javafx.scene.control.ProgressIndicator;
import javafx.scene.control.TextField;

import javafx.stage.Stage;

public class RegisterController {

    @FXML
    private TextField fullNameField;

    @FXML
    private TextField employeeIdField;

    @FXML
    private TextField departmentField;

    @FXML
    private TextField usernameField;

    @FXML
    private TextField emailField;

    @FXML
    private PasswordField passwordField;

    @FXML
    private TextField passwordVisibleField;

    @FXML
    private Button passwordEyeButton;

    @FXML
    private PasswordField confirmPasswordField;

    @FXML
    private TextField confirmPasswordVisibleField;

    @FXML
    private Button confirmPasswordEyeButton;

    @FXML
    private Label messageLabel;

    @FXML
    private Button registerButton;

    @FXML
    private ProgressIndicator loadingIndicator;


    private final RegisterService registerService =
            new RegisterService();


    private boolean passwordVisible;
    private boolean confirmPasswordVisible;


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

        passwordVisible =
                false;

        confirmPasswordVisible =
                false;
    }


    @FXML
    private void togglePasswordVisibility() {

        passwordVisible =
                togglePassword(
                        passwordField,
                        passwordVisibleField,
                        passwordEyeButton,
                        passwordVisible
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
                    hiddenField.getText().length()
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
                visibleField.getText().length()
        );

        return true;
    }


    @FXML
    private void handleRegister() {

        String fullName =
                fullNameField.getText().trim();

        String employeeId =
                employeeIdField.getText().trim();

        String department =
                departmentField.getText().trim();

        String username =
                usernameField.getText().trim();

        String email =
                emailField.getText().trim();

        String password =
                getPassword();

        String confirmPassword =
                getConfirmPassword();


        String validation =
                registerService
                        .validateRegistration(
                                fullName,
                                employeeId,
                                department,
                                username,
                                email,
                                password,
                                confirmPassword
                        );


        if (validation != null) {

            UIHelper.showError(
                    messageLabel,
                    validation
            );

            showRegistrationFailure(
                    validation
            );

            return;
        }


        UIHelper.hideMessage(
                messageLabel
        );


        setLoading(
                true
        );


        Task<Void> registrationTask =
                new Task<>() {

                    @Override
                    protected Void call()
                            throws Exception {

                        registerService
                                .registerEmployee(
                                        fullName,
                                        employeeId,
                                        department,
                                        username,
                                        email,
                                        password,
                                        confirmPassword
                                );

                        return null;
                    }
                };


        registrationTask.setOnSucceeded(
                event -> {

                    setLoading(
                            false
                    );

                    UIHelper.hideMessage(
                            messageLabel
                    );

                    showRegistrationSuccess(
                            email
                    );
                }
        );


        registrationTask.setOnFailed(
                event -> {

                    setLoading(
                            false
                    );


                    Throwable exception =
                            registrationTask
                                    .getException();


                    if (exception != null) {
                        exception.printStackTrace();
                    }


                    String message =
                            exception == null
                                    || exception.getMessage() == null
                                    || exception.getMessage().isBlank()
                                    ? "Unable to create account."
                                    : exception.getMessage();


                    UIHelper.showError(
                            messageLabel,
                            message
                    );


                    showRegistrationFailure(
                            message
                    );
                }
        );


        Thread thread =
                new Thread(
                        registrationTask,
                        "registration-task"
                );


        thread.setDaemon(
                true
        );


        thread.start();
    }


    private String getPassword() {

        return passwordVisible
                ? passwordVisibleField.getText()
                : passwordField.getText();
    }


    private String getConfirmPassword() {

        return confirmPasswordVisible
                ? confirmPasswordVisibleField.getText()
                : confirmPasswordField.getText();
    }


    private void showRegistrationSuccess(
            String email
    ) {

        ButtonType signInButton =
                new ButtonType(
                        "Go to Sign In",
                        ButtonBar.ButtonData.OK_DONE
                );


        Alert alert =
                new Alert(
                        Alert.AlertType.INFORMATION
                );


        alert.setTitle(
                "Account Created Successfully"
        );

        alert.setHeaderText(
                "Registration completed"
        );

        alert.setContentText(
                "Your employee account has been created successfully.\n\n"
                        + "You can now sign in using:\n"
                        + email
        );

        alert.getButtonTypes().setAll(
                signInButton
        );

        alert.showAndWait();

        goToLogin();
    }


    private void showRegistrationFailure(
            String message
    ) {

        String lower =
                message == null
                        ? ""
                        : message.toLowerCase();


        String suggestion;


        if (
                lower.contains("already")
                        || lower.contains("exist")
                        || lower.contains("duplicate")
        ) {

            suggestion =
                    "Suggestion:\n"
                            + "• Check whether the email, Employee ID, or username is already registered.\n"
                            + "• If you already have an account, return to Sign In.";

        } else if (
                lower.contains("email")
        ) {

            suggestion =
                    "Suggestion:\n"
                            + "Please check the email address and enter a valid email.";

        } else if (
                lower.contains("password")
        ) {

            suggestion =
                    "Suggestion:\n"
                            + "Use matching passwords that satisfy the password requirements.";

        } else {

            suggestion =
                    "Suggestion:\n"
                            + "• Check all registration information.\n"
                            + "• Check your internet connection.\n"
                            + "• If the problem continues, contact the administrator.";
        }


        Alert alert =
                new Alert(
                        Alert.AlertType.ERROR
                );


        alert.setTitle(
                "Registration Failed"
        );

        alert.setHeaderText(
                "Unable to create account"
        );

        alert.setContentText(
                (message == null
                        || message.isBlank()
                        ? "Unable to create account."
                        : message)
                        + "\n\n"
                        + suggestion
        );

        alert.showAndWait();
    }


    @FXML
    private void goToLogin() {

        Stage stage =
                (Stage) registerButton
                        .getScene()
                        .getWindow();


        NavigationManager.navigate(
                stage,
                "/fxml/auth/login.fxml"
        );
    }


    private void setLoading(
            boolean loading
    ) {

        fullNameField.setDisable(loading);
        employeeIdField.setDisable(loading);
        departmentField.setDisable(loading);
        usernameField.setDisable(loading);
        emailField.setDisable(loading);
        passwordField.setDisable(loading);
        passwordVisibleField.setDisable(loading);
        confirmPasswordField.setDisable(loading);
        confirmPasswordVisibleField.setDisable(loading);
        passwordEyeButton.setDisable(loading);
        confirmPasswordEyeButton.setDisable(loading);
        registerButton.setDisable(loading);

        loadingIndicator.setVisible(loading);
        loadingIndicator.setManaged(loading);

        registerButton.setText(
                loading
                        ? "Creating Account..."
                        : "Create Account"
        );
    }
}
