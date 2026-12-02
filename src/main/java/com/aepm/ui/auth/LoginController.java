package com.aepm.ui.auth;

import com.aepm.logic.auth.AuthService;
import com.aepm.logic.deadline.DeadlineEscalationScheduler;

import com.aepm.model.Role;
import com.aepm.model.User;

import com.aepm.ui.components.UIHelper;
import com.aepm.ui.navigation.NavigationManager;

import com.aepm.util.PerformanceTimer;

import javafx.concurrent.Task;
import javafx.fxml.FXML;

import javafx.scene.control.Alert;
import javafx.scene.control.Button;
import javafx.scene.control.Label;
import javafx.scene.control.PasswordField;
import javafx.scene.control.ProgressIndicator;
import javafx.scene.control.TextField;
import com.aepm.ui.common.AEPMDialog;
import javafx.stage.Stage;

public class LoginController {

    @FXML
    private TextField emailField;

    @FXML
    private PasswordField passwordField;

    @FXML
    private TextField passwordVisibleField;

    @FXML
    private Button passwordEyeButton;

    @FXML
    private Label errorLabel;

    @FXML
    private Button loginButton;

    @FXML
    private ProgressIndicator loadingIndicator;


    private final AuthService authService =
            new AuthService();


    private boolean passwordVisible;


    @FXML
    public void initialize() {

        UIHelper.hideMessage(
                errorLabel
        );

        loadingIndicator.setVisible(
                false
        );

        loadingIndicator.setManaged(
                false
        );

        passwordVisible =
                false;
    }


    @FXML
    private void togglePasswordVisibility() {

        if (passwordVisible) {

            passwordField.setText(
                    passwordVisibleField.getText()
            );

            passwordField.setVisible(
                    true
            );

            passwordField.setManaged(
                    true
            );

            passwordVisibleField.setVisible(
                    false
            );

            passwordVisibleField.setManaged(
                    false
            );

            passwordEyeButton.setText(
                    "👁"
            );

            passwordVisible =
                    false;

            passwordField.requestFocus();

            passwordField.positionCaret(
                    passwordField.getText().length()
            );

        } else {

            passwordVisibleField.setText(
                    passwordField.getText()
            );

            passwordVisibleField.setVisible(
                    true
            );

            passwordVisibleField.setManaged(
                    true
            );

            passwordField.setVisible(
                    false
            );

            passwordField.setManaged(
                    false
            );

            passwordEyeButton.setText(
                    "🙈"
            );

            passwordVisible =
                    true;

            passwordVisibleField.requestFocus();

            passwordVisibleField.positionCaret(
                    passwordVisibleField.getText().length()
            );
        }
    }


    @FXML
    private void handleLogin() {

        String email =
                emailField
                        .getText()
                        .trim();

        String password =
                getPassword();


        String validationMessage =
                authService
                        .validateLoginInput(
                                email,
                                password
                        );


        if (validationMessage != null) {

            UIHelper.showError(
                    errorLabel,
                    validationMessage
            );

            return;
        }


        long performanceStart =
                PerformanceTimer.start();


        UIHelper.hideMessage(
                errorLabel
        );


        setLoading(
                true
        );


        Task<User> loginTask =
                new Task<>() {

                    @Override
                    protected User call()
                            throws Exception {

                        return authService.login(
                                email,
                                password
                        );
                    }
                };


        loginTask.setOnSucceeded(
                event -> {

                    setLoading(
                            false
                    );


                    User user =
                            loginTask.getValue();


                    try {

                        navigateByRole(
                                user
                        );


                        PerformanceTimer.stopMillis(
                                "Login",
                                performanceStart
                        );


                        DeadlineEscalationScheduler
                                .getInstance()
                                .stop();


                        System.out.println(
                                "[Deadline Scheduler] Automatic processing is handled by Supabase."
                        );

                    } catch (Exception e) {

                        PerformanceTimer.stopMillis(
                                "Login - Navigation Failed",
                                performanceStart
                        );

                        showLoginFailure(
                                e
                        );
                    }
                }
        );


        loginTask.setOnFailed(
                event -> {

                setLoading(false);


                PerformanceTimer.stopMillis(
                        "Login - Failed",
                        performanceStart
                );


                Throwable exception =
                        loginTask.getException();


                if (exception != null) {

                        System.err.println(
                                "========================================"
                        );

                        System.err.println(
                                "[LOGIN ERROR]"
                        );

                        exception.printStackTrace();

                        System.err.println(
                                "========================================"
                        );
                }


                String rawMessage;

                if (exception == null) {

                        rawMessage =
                                "Login failed.";

                } else if (
                        exception.getMessage() == null
                                || exception.getMessage().isBlank()
                ) {

                        rawMessage =
                                exception
                                        .getClass()
                                        .getSimpleName();

                } else {

                        rawMessage =
                                exception.getMessage();
                }


                // =====================================================
                // FRIENDLY LOGIN MESSAGE
                // =====================================================

                String popupMessage =
                        buildLoginErrorMessage(
                                rawMessage
                        );


                // Keep the small inline error message
                UIHelper.showError(
                        errorLabel,
                        rawMessage
                );


                // Professional AEPM popup
                AEPMDialog.showError(
                        loginButton
                                .getScene()
                                .getWindow(),

                        "Sign In Failed",

                        popupMessage
                );
                }
        );


        Thread thread =
                new Thread(
                        loginTask,
                        "login-task"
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


    private void showLoginFailure(
            Throwable exception
    ) {

        String message =
                exception == null
                        || exception.getMessage() == null
                        || exception.getMessage().isBlank()
                        ? "Login failed."
                        : exception.getMessage();


        UIHelper.showError(
                errorLabel,
                message
        );


        String lower =
                message.toLowerCase();


        String suggestion;


        if (
                lower.contains("invalid")
                        || lower.contains("password")
                        || lower.contains("credentials")
        ) {

            suggestion =
                    "Suggestion:\n"
                            + "• Check your email and password.\n"
                            + "• Use Forgot Password if you cannot remember your password.";

        } else if (
                lower.contains("inactive")
        ) {

            suggestion =
                    "Suggestion:\n"
                            + "Please contact the administrator to reactivate your account.";

        } else if (
                lower.contains("profile")
        ) {

            suggestion =
                    "Suggestion:\n"
                            + "Your authentication account exists but the employee profile could not be loaded. "
                            + "Please contact the administrator.";

        } else {

            suggestion =
                    "Suggestion:\n"
                            + "• Check your internet connection.\n"
                            + "• Verify your login information and try again.";
        }


        Alert alert =
                new Alert(
                        Alert.AlertType.ERROR
                );


        alert.setTitle(
                "Sign In Failed"
        );


        alert.setHeaderText(
                "Unable to sign in"
        );


        alert.setContentText(
                message
                        + "\n\n"
                        + suggestion
        );


        alert.showAndWait();
    }


    private void navigateByRole(
            User user
    ) {

        Stage stage =
                (Stage) loginButton
                        .getScene()
                        .getWindow();


        Role role =
                user.getRole();


        switch (role) {

            case ADMINISTRATOR ->
                    NavigationManager.navigate(
                            stage,
                            "/fxml/admin/adminHome.fxml"
                    );

            case MANAGER ->
                    NavigationManager.navigate(
                            stage,
                            "/fxml/manager/managerHome.fxml"
                    );

            case EMPLOYEE ->
                    NavigationManager.navigate(
                            stage,
                            "/fxml/employee/employeeHome.fxml"
                    );
        }
    }


    private void setLoading(
            boolean loading
    ) {

        loginButton.setDisable(
                loading
        );

        emailField.setDisable(
                loading
        );

        passwordField.setDisable(
                loading
        );

        passwordVisibleField.setDisable(
                loading
        );

        passwordEyeButton.setDisable(
                loading
        );

        loadingIndicator.setVisible(
                loading
        );

        loadingIndicator.setManaged(
                loading
        );

        loginButton.setText(
                loading
                        ? "Signing In..."
                        : "Sign In"
        );
    }


    @FXML
    private void goToRegister() {

        Stage stage =
                (Stage) loginButton
                        .getScene()
                        .getWindow();


        NavigationManager.navigate(
                stage,
                "/fxml/auth/register.fxml"
        );
    }


    @FXML
    private void goToForgotPassword() {

        Stage stage =
                (Stage) loginButton
                        .getScene()
                        .getWindow();


        NavigationManager.navigate(
                stage,
                "/fxml/auth/forgot.fxml"
        );
    }

        private String buildLoginErrorMessage(
                String message
        ) {

        if (
                message == null
                        || message.isBlank()
        ) {

                return "Unable to sign in.\n\n"
                        + "Please check your email and password and try again.";
        }


        String lower =
                message.toLowerCase();


        // =========================================================
        // INVALID CREDENTIALS
        // =========================================================

        if (
                lower.contains(
                        "invalid login credentials"
                )
                        || lower.contains(
                        "invalid_credentials"
                )
        ) {

                return "The email or password you entered is incorrect."
                        + "\n\n"
                        + "Suggestions:"
                        + "\n• Check that your email address is correct."
                        + "\n• Re-enter your password carefully."
                        + "\n• Use Forgot Password if you cannot remember your password.";
        }


        // =========================================================
        // USER PROFILE DOES NOT EXIST
        // =========================================================

        if (
                lower.contains(
                        "user profile does not exist"
                )
                        || lower.contains(
                        "unable to load user profile"
                )
        ) {

                return "Your authentication account exists, but the AEPM user profile "
                        + "could not be found."
                        + "\n\n"
                        + "Please contact the system administrator.";
        }


        // =========================================================
        // INACTIVE ACCOUNT
        // =========================================================

        if (
                lower.contains(
                        "inactive"
                )
        ) {

                return "Your account is currently inactive."
                        + "\n\n"
                        + "Please contact the system administrator to reactivate your account.";
        }


        // =========================================================
        // ROLE NOT ASSIGNED
        // =========================================================

        if (
                lower.contains(
                        "no role"
                )
                        || lower.contains(
                        "role is assigned"
                )
        ) {

                return "No system role is assigned to this account."
                        + "\n\n"
                        + "Please contact the system administrator.";
        }


        // =========================================================
        // SESSION / CONNECTION
        // =========================================================

        if (
                lower.contains(
                        "timeout"
                )
                        || lower.contains(
                        "connection"
                )
                        || lower.contains(
                        "network"
                )
        ) {

                return "AEPM could not connect to the authentication service."
                        + "\n\n"
                        + "Please check your internet connection and try again.";
        }


        // =========================================================
        // DEFAULT
        // =========================================================

        return message;
        }
}
